package app.nsvault.android;

import android.app.Activity;
import android.content.res.Configuration;
import android.content.Intent;
import android.net.Uri;
import java.io.InputStream;
import java.io.File;
import java.io.OutputStream;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import org.json.JSONObject;
import android.os.Bundle;
import android.os.Build;
import android.graphics.Insets;
import android.graphics.Rect;
import android.view.View;
import android.view.WindowInsets;
import android.webkit.*;
import java.io.IOException;
import android.widget.FrameLayout;
import android.widget.Button;

public class VaultActivity extends Activity {
    static final int INSTALL_PERMISSION=3;
    private VaultUpdates updates;
    private LocalSync localSync;
    private WebView web;
    private FrameLayout container;
    private static final String HOST = "vault.invalid";
    private String pendingEntryLink;
    private boolean entryFormReady;
    private boolean keyboardVisible;
    private boolean resumed;
    private boolean rendererRetried;
    private Button reloadButton;

    private ValueCallback<Uri[]> albumPicker;
    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        updates=new VaultUpdates(this);
        localSync=new LocalSync(this);
        container = new FrameLayout(this);
        container.setBackgroundColor(0xfffafbf7);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            container.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                setKeyboardVisible(insets.isVisible(WindowInsets.Type.ime()));
                view.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return WindowInsets.CONSUMED;
            });
        } else {
            final Rect visibleFrame = new Rect();
            final int[] rootPosition = new int[2];
            container.getViewTreeObserver().addOnGlobalLayoutListener(() -> {
                container.getWindowVisibleDisplayFrame(visibleFrame);
                View root = container.getRootView();
                root.getLocationOnScreen(rootPosition);
                int covered = rootPosition[1] + root.getHeight() - visibleFrame.bottom;
                setKeyboardVisible(covered > 100 * getResources().getDisplayMetrics().density);
            });
        }
        setContentView(container);
        if(saved==null)receiveIntent(getIntent());
        else pendingEntryLink=saved.getString("pending-entry");
        createWebView();
    }

    private void createWebView() {
        web = new WebView(this);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        container.addView(web);
        applyAppearance(getSharedPreferences("appearance", MODE_PRIVATE).getBoolean("dark", isSystemDark()));
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.getSettings().setAllowFileAccess(false);
        web.getSettings().setAllowContentAccess(false);
        WebView.setWebContentsDebuggingEnabled(BuildConfig.DEBUG);
        web.setWebChromeClient(new WebChromeClient(){
            // WebView otherwise stretches its system play icon across videos awaiting a frame.
            @Override public android.graphics.Bitmap getDefaultVideoPoster() {
                return android.graphics.Bitmap.createBitmap(1, 1, android.graphics.Bitmap.Config.ARGB_8888);
            }
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> reply, FileChooserParams params){
                if(albumPicker!=null)albumPicker.onReceiveValue(null);
                albumPicker=reply;
                String[] types=params.getAcceptTypes();
                Intent pick=new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(types.length==1 && !types[0].isEmpty()?types[0]:"*/*")
                    .putExtra(Intent.EXTRA_ALLOW_MULTIPLE,params.getMode()==FileChooserParams.MODE_OPEN_MULTIPLE);
                if(types.length>1)pick.putExtra(Intent.EXTRA_MIME_TYPES,types);
                try{startActivityForResult(pick,31);}catch(android.content.ActivityNotFoundException e){albumPicker=null;reply.onReceiveValue(null);}
                return true;
            }
        });
        web.addJavascriptInterface(localSync,"VaultSync");
        web.addJavascriptInterface(new LibraryStorage(), "VaultLibrary");
        web.setWebViewClient(new WebViewClient() {
            @Override public void onPageFinished(WebView view, String url) {
                if (HOST.equals(Uri.parse(url).getHost())) updateKeyboardVisibility();
            }
            @Override public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                container.removeView(view);
                view.destroy();
                if (view == web) {
                    web = null;
                    albumPicker = null;
                    entryFormReady = false;
                    android.util.Log.w("NSVault", "WebView renderer exited. Crashed: " + detail.didCrash());
                    if (resumed) container.post(VaultActivity.this::restoreWebView);
                }
                return true;
            }
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                if(r.isForMainFrame() && r.getUrl().toString().equals("https://github.com/"+VaultUpdates.REPO)){
                    try { startActivity(new Intent(Intent.ACTION_VIEW, r.getUrl())); }
                    catch(android.content.ActivityNotFoundException ignored){ /* The address remains visible in Settings. */ }
                    return true;
                }
                return !HOST.equals(r.getUrl().getHost());
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                Uri uri = r.getUrl();
                String path = uri.getPath();
                if (HOST.equals(uri.getHost()) && path != null && !path.contains("..")) {
                    if (path.startsWith("/album-media/")) {
                        return AlbumStream.open(r, localSync, new File(getFilesDir(), "sync/media"));
                    }
                    if(path.startsWith("/custom/")){
                        String cue=path.substring(8);
                        if(validCue(cue)){
                            try{return new WebResourceResponse(getSharedPreferences("audio",MODE_PRIVATE).getString(cue,"audio/mpeg"),
                                null,new java.io.FileInputStream(soundFile(cue)));}catch(IOException ignored){}
                        }
                    }
                    String ext = path.substring(path.lastIndexOf('.') + 1);
                    String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
                    if (ext.equals("js")) mime = "text/javascript";
                    if (mime == null) mime = "application/octet-stream";
                    try {
                        return new WebResourceResponse(mime, null, getAssets().open(path.substring(1)));
                    } catch (IOException ignored) { }
                }
                return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", null, null);
            }
        });
        web.loadUrl("https://" + HOST + "/index.html");
    }

    private void restoreWebView() {
        if (!resumed || web != null || reloadButton != null || isFinishing() || isDestroyed()) return;
        if (!rendererRetried) {
            rendererRetried = true;
            createWebView();
            return;
        }
        reloadButton = new Button(this);
        reloadButton.setText(R.string.reload_vault);
        reloadButton.setOnClickListener(button -> {
            container.removeView(button);
            reloadButton = null;
            createWebView();
        });
        container.addView(reloadButton, new FrameLayout.LayoutParams(-2,-2,android.view.Gravity.CENTER));
    }
    private void setKeyboardVisible(boolean visible) {
        if (keyboardVisible == visible) return;
        keyboardVisible = visible;
        updateKeyboardVisibility();
    }

    private void updateKeyboardVisibility() {
        if (web != null) web.evaluateJavascript("document.documentElement.toggleAttribute('data-ime'," + keyboardVisible + ")", null);
    }
    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        receiveIntent(intent);
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putString("pending-entry",pendingEntryLink);
    }

    private void receiveIntent(Intent intent) {
        Uri uri=intent.getData();
        if(!Intent.ACTION_VIEW.equals(intent.getAction()) || uri==null
            || !"nsvault".equals(uri.getScheme()) || !("collection".equals(uri.getEncodedAuthority()) && "/add".equals(uri.getPath())
                 || "sync".equals(uri.getEncodedAuthority()) && "/pair".equals(uri.getPath())))return;
        pendingEntryLink=uri.toString();
        dispatchEntryLink();
    }

    private void dispatchEntryLink() {
        if(!entryFormReady || pendingEntryLink==null)return;
        callback("receiveEntryLink",pendingEntryLink);
        pendingEntryLink=null;
    }
    private boolean isSystemDark() {
        return (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
            == Configuration.UI_MODE_NIGHT_YES;
    }

    private void applyAppearance(boolean dark) {
        int color = dark ? 0xff222423 : 0xfffafaf9;
        setTheme(dark ? android.R.style.Theme_Material_NoActionBar : android.R.style.Theme_Material_Light_NoActionBar);
        container.setBackgroundColor(color);
        web.setBackgroundColor(color);
        getWindow().setStatusBarColor(color);
        getWindow().setNavigationBarColor(color);
        getWindow().getDecorView().setSystemUiVisibility(dark ? 0 :
            View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
    }

    @Override public void onConfigurationChanged(Configuration config) {
        super.onConfigurationChanged(config);
        if (web != null) web.evaluateJavascript("window.refreshAppearance?.()", null);
    }

    private static final String[] CUES={"shelf-step","open-card","close-card"};
    private static final int SOUND_BASE=10;
    private final java.util.concurrent.ExecutorService soundIO=java.util.concurrent.Executors.newSingleThreadExecutor();
    private java.io.File soundFile(String cue){return new java.io.File(getFilesDir(),cue+".audio");}
    private boolean validCue(String cue){return java.util.Arrays.asList(CUES).contains(cue);}
    private String pendingExport;
    private static final int IMPORT = 1, EXPORT = 2, DIAGNOSTICS = 4;

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if(request==31){
            ValueCallback<Uri[]> reply=albumPicker;albumPicker=null;
            if(reply!=null){
                java.util.ArrayList<Uri> selected=new java.util.ArrayList<>();
                if(result==RESULT_OK && data!=null){
                    if(data.getClipData()!=null){for(int i=0;i<data.getClipData().getItemCount();i++)selected.add(data.getClipData().getItemAt(i).getUri());}
                    else if(data.getData()!=null)selected.add(data.getData());
                }
                reply.onReceiveValue(selected.isEmpty()?null:selected.toArray(new Uri[0]));
            }
            return;
        }
        if(request==INSTALL_PERMISSION){updates.permissionReturned();return;}
        if(request>=SOUND_BASE && request<SOUND_BASE+CUES.length){
            if(result!=RESULT_OK || data==null || data.getData()==null)return;
            Uri selected=data.getData();
            String cue=CUES[request-SOUND_BASE];
            soundIO.execute(()->{
                java.io.File temp=new java.io.File(getFilesDir(),cue+".tmp");
                try{
                    try(InputStream in=getContentResolver().openInputStream(selected);OutputStream out=new java.io.FileOutputStream(temp)){
                        if(in==null)throw new IOException();
                        byte[] block=new byte[16384];int n;
                        while((n=in.read(block))!=-1)out.write(block,0,n);
                    }
                    android.media.MediaMetadataRetriever meta=new android.media.MediaMetadataRetriever();
                    try{
                        meta.setDataSource(temp.getPath());
                        if(!"yes".equals(meta.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO)))throw new IOException();
                    }finally{meta.release();}
                    if(!temp.renameTo(soundFile(cue)))throw new IOException();
                    getSharedPreferences("audio",MODE_PRIVATE).edit().putString(cue,getContentResolver().getType(selected)).apply();
                    callback("soundChanged",cue);
                }catch(Exception e){callback("backupNotice","无法读取这个音频文件");}
                finally{temp.delete();}
            });
            return;
        }
        if (request != IMPORT && request != EXPORT && request != DIAGNOSTICS) return;
        String text = pendingExport;
        pendingExport = null;
        if (result != RESULT_OK || data == null || data.getData() == null) return;
        Uri uri = data.getData();
        new Thread(() -> {
            try {
                if (request == IMPORT) {
                    try (InputStream in = getContentResolver().openInputStream(uri);
                         ByteArrayOutputStream out = new ByteArrayOutputStream()) {
                        if (in == null) throw new IOException();
                        byte[] chunk = new byte[8192];
                        int count;
                        while ((count = in.read(chunk)) != -1) out.write(chunk, 0, count);
                        callback("receiveBackup", out.toString("UTF-8"));
                    }
                } else {
                    if (text == null) throw new IOException();
                    try (OutputStream out = getContentResolver().openOutputStream(uri, "wt")) {
                        if (out == null) throw new IOException();
                        out.write(text.getBytes(StandardCharsets.UTF_8));
                    }
                    callback("backupNotice", request == DIAGNOSTICS ? "已导出诊断日志" : "已导出收藏备份");
                }
            } catch (Exception error) {
                callback("backupNotice", request == DIAGNOSTICS ? "无法导出诊断日志" : "读写备份失败");
            }
        }).start();
    }

    void callback(String method, String value) {
        runOnUiThread(() -> {
            if (web != null) web.evaluateJavascript("window." + method + "(" + JSONObject.quote(value) + ")", null);
        });
    }
    private void exportJSON(String text, String filename, int request) {
        runOnUiThread(() -> {
            pendingExport = text;
            Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT).setType("application/json");
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.putExtra(Intent.EXTRA_TITLE, filename);
            startActivityForResult(intent, request);
        });
    }

    private final class LibraryStorage {
        @JavascriptInterface public void entryReady(){
            runOnUiThread(()->{
                if (web == null) return;
                rendererRetried = false;
                entryFormReady=true;
                dispatchEntryLink();
            });
        }
        @JavascriptInterface public void openSource(String url){
            Uri uri=Uri.parse(url);
            if(!"https".equals(uri.getScheme()) || !java.util.Arrays.asList("docs.google.com","www.nintendo.co.jp","www.nintendo.com","www.layton.jp","www.spike-chunsoft.co.jp").contains(uri.getHost()))return;
            runOnUiThread(()->{try{startActivity(new Intent(Intent.ACTION_VIEW,uri));}catch(android.content.ActivityNotFoundException ignored){}});
        }
        @JavascriptInterface public String soundURL(String cue){
            return validCue(cue) && soundFile(cue).isFile()?"/custom/"+cue+"?v="+soundFile(cue).lastModified():"";
        }
        @JavascriptInterface public void chooseSound(String cue){
            int index=java.util.Arrays.asList(CUES).indexOf(cue);
            if(index<0)return;
            runOnUiThread(()->startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("audio/*"),SOUND_BASE+index));
        }
        @JavascriptInterface public void resetSounds(){
            soundIO.execute(()->{for(String cue:CUES)soundFile(cue).delete();callback("soundChanged","");});
        }
        @JavascriptInterface public String version(){return BuildConfig.VERSION_NAME;}
        @JavascriptInterface public boolean streamsAlbum(){return true;}
        @JavascriptInterface public void checkUpdate(boolean cold){runOnUiThread(()->updates.check(cold));}
        @JavascriptInterface public void installUpdate(){runOnUiThread(()->updates.install());}
        @JavascriptInterface public boolean systemDark() { return isSystemDark(); }

        @JavascriptInterface public void setAppearance(boolean dark) {
            runOnUiThread(() -> {
                getSharedPreferences("appearance", MODE_PRIVATE).edit().putBoolean("dark", dark).apply();
                applyAppearance(dark);
            });
        }

        @JavascriptInterface public void exportFile(String text) {
            exportJSON(text, "NSVault-collection.json", EXPORT);
        }
        @JavascriptInterface public void exportDiagnostics(String text) {
            exportJSON(text, "NSVault-diagnostics.json", DIAGNOSTICS);
        }
        @JavascriptInterface public void importFile() {
            runOnUiThread(() -> startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), IMPORT));
        }

        @JavascriptInterface public String read() {
            return getSharedPreferences("library", MODE_PRIVATE).getString("records", null);
        }

        @JavascriptInterface public boolean write(String records) {
            return getSharedPreferences("library", MODE_PRIVATE).edit().putString("records", records).commit();
        }
    }

    @Override protected void onResume(){super.onResume();resumed=true;restoreWebView();updates.resume();}
    @Override protected void onPause(){resumed=false;updates.pause();super.onPause();}
    @Override protected void onDestroy(){
        if (web != null) { container.removeView(web); web.destroy(); web=null; }
        localSync.close();updates.destroy();soundIO.shutdown();super.onDestroy();
    }
    @Override public void onBackPressed() {
        if (web == null) { super.onBackPressed(); return; }
        web.evaluateJavascript("window.vaultBack ? vaultBack() : false", handled -> {
            if (!"true".equals(handled)) super.onBackPressed();
        });
    }
}
