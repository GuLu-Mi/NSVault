package app.nsvault.android;

import android.app.DownloadManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class VaultUpdates {
    static final String REPO = "GuLu-Mi/NSVault";
    private static final Pattern APK = Pattern.compile("NSVault-Android-([0-9]{1,6}\\.[0-9]{1,6}\\.[0-9]{1,6})\\.apk");
    private final VaultActivity activity;
    private final DownloadManager downloads;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private String status = "idle", version = "", url, digest;
    private long download = -1;
    private final android.content.SharedPreferences pending;
    private boolean resumed, checked, prompt, installWhenReady;
    private File file;

    VaultUpdates(VaultActivity activity) {
        this.activity = activity;
        downloads = (DownloadManager)activity.getSystemService(Context.DOWNLOAD_SERVICE);
        pending=activity.getSharedPreferences("pending-update",Context.MODE_PRIVATE);
        download=pending.getLong("id",-1);
        if(download>=0){
            version=pending.getString("version","");
            if(version.matches("[0-9]{1,6}(\\.[0-9]{1,6}){2}") && compare(version,BuildConfig.VERSION_NAME)>0){
                url=pending.getString("url","");digest=pending.getString("digest","");
                file=new File(activity.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),"NSVault-Android-"+version+".apk");
                status="downloading";
            }else{downloads.remove(download);pending.edit().clear().apply();download=-1;}
        }
    }

    static int compare(String left, String right) {
        String[] a = left.split("\\."), b = right.split("\\.");
        for (int i=0; i<3; i++) {
            int diff = Integer.compare(Integer.parseInt(a[i]), Integer.parseInt(b[i]));
            if (diff != 0) return diff;
        }
        return 0;
    }

    private void emit(String state) {
        status = state;
        if (activity.isDestroyed()) return;
        JSONObject payload = new JSONObject();
        try {
            payload.put("state",status).put("version",version).put("prompt",prompt && resumed && state.equals("available"));
        } catch (org.json.JSONException impossible) { throw new AssertionError(impossible); }
        activity.callback("updateStatus",payload.toString());
        if (resumed && state.equals("available")) prompt=false;
    }

    void check(boolean cold) {
        if ((cold && checked) || status.equals("checking") || download >= 0) { emit(status); return; }
        checked=true;
        prompt=cold;
        emit("checking");
        new Thread(()->{
            try {
                JSONObject newest=null;
                String best="";
                for (int page=1;;page++) {
                    URL api=new URL("https://api.github.com/repos/"+REPO+"/releases?per_page=100&page="+page);
                    HttpURLConnection connection=(HttpURLConnection)api.openConnection();
                    connection.setConnectTimeout(10000); connection.setReadTimeout(15000);
                    connection.setRequestProperty("User-Agent","NSVault-Android/"+BuildConfig.VERSION_NAME);
                    JSONArray releases;
                    try (InputStream in=connection.getInputStream(); ByteArrayOutputStream bytes=new ByteArrayOutputStream()) {
                        byte[] block=new byte[8192];int n;
                        while ((n=in.read(block))!=-1) bytes.write(block,0,n);
                        releases=new JSONArray(bytes.toString("UTF-8"));
                    } finally { connection.disconnect(); }
                    for(int i=0;i<releases.length();i++){
                        JSONObject release=releases.getJSONObject(i);
                        if(release.getBoolean("draft") || release.getBoolean("prerelease")) continue;
                        JSONArray assets=release.getJSONArray("assets");
                        for(int j=0;j<assets.length();j++){
                            JSONObject asset=assets.getJSONObject(j);
                            Matcher match=APK.matcher(asset.optString("name"));
                            if(!match.matches() || !"uploaded".equals(asset.optString("state"))) continue;
                            if(!asset.optString("browser_download_url").startsWith("https://github.com/"+REPO+"/releases/download/")) continue;
                            if(best.isEmpty() || compare(match.group(1),best)>0){best=match.group(1);newest=asset;}
                        }
                    }
                    if(releases.length()<100) break;
                }
                String found=best; JSONObject asset=newest;
                ui.post(()->{
                    version=found;
                    if(asset==null){emit("unpublished");return;}
                    if(compare(found,BuildConfig.VERSION_NAME)<=0){emit("current");return;}
                    url=asset.optString("browser_download_url"); digest=asset.optString("digest");
                    emit("available");
                });
            } catch(Exception e){ui.post(()->emit("checkFailed"));}
        },"vault-update-check").start();
    }

    void install() {
        if(status.equals("ready")) { openInstaller(); return; }
        if(!status.equals("available") && !status.equals("downloadFailed")) return;
        try {
            File dir=activity.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS);
            if(dir==null) throw new IOException();
            String name="NSVault-Android-"+version+".apk";
            file=new File(dir,name);
            if(file.exists() && !file.delete()) throw new IOException();
            DownloadManager.Request request=new DownloadManager.Request(Uri.parse(url))
                .setTitle("NS Vault "+version).setMimeType("application/vnd.android.package-archive")
                .setDestinationInExternalFilesDir(activity,Environment.DIRECTORY_DOWNLOADS,name);
            download=downloads.enqueue(request);
            pending.edit().putLong("id",download).putString("version",version).putString("url",url).putString("digest",digest).apply();
            installWhenReady=true;
            emit("downloading"); poll.run();
        } catch(Exception e){failed();}
    }
    private void failed(){
        if(activity.isDestroyed())return;
        if(download>=0)downloads.remove(download);
        pending.edit().clear().apply();
        download=-1;
        emit("downloadFailed");
    }
    private final Runnable poll=new Runnable(){
        public void run(){
            if(!resumed || download<0 || !status.equals("downloading")) return;
            try(Cursor c=downloads.query(new DownloadManager.Query().setFilterById(download))){
                if(c==null || !c.moveToFirst()){failed();return;}
                int s=c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS));
                if(s==DownloadManager.STATUS_FAILED){failed();return;}
                if(s==DownloadManager.STATUS_SUCCESSFUL){emit("verifying");verify();return;}
                ui.postDelayed(this,750);
            }catch(Exception e){failed();}
        }
    };

    private void verify(){
        new Thread(()->{
            try {
                PackageManager pm=activity.getPackageManager();
                PackageInfo apk=pm.getPackageArchiveInfo(file.getPath(),PackageManager.GET_SIGNING_CERTIFICATES);
                PackageInfo installed=pm.getPackageInfo(activity.getPackageName(),PackageManager.GET_SIGNING_CERTIFICATES);
                if(apk==null || !installed.packageName.equals(apk.packageName) || !version.equals(apk.versionName)
                    || apk.getLongVersionCode()<=installed.getLongVersionCode() || apk.signingInfo==null ||
                    !Arrays.equals(apk.signingInfo.getApkContentsSigners(),installed.signingInfo.getApkContentsSigners())) throw new IOException();
                if(digest.startsWith("sha256:")){
                    MessageDigest hash=MessageDigest.getInstance("SHA-256");
                    try(InputStream in=new java.io.FileInputStream(file)){
                        byte[] buffer=new byte[65536];int n;
                        while((n=in.read(buffer))!=-1) hash.update(buffer,0,n);
                    }
                    StringBuilder hex=new StringBuilder("sha256:");
                    for(byte b:hash.digest()) hex.append(String.format(java.util.Locale.ROOT,"%02x",b));
                    if(!digest.contentEquals(hex)) throw new IOException();
                }
                ui.post(()->{if(activity.isDestroyed())return;emit("ready");if(resumed && installWhenReady)openInstaller();installWhenReady=false;});
            }catch(Exception e){ui.post(()->failed());}
        },"vault-update-verify").start();
    }
    private void openInstaller(){
        try{
            if(!activity.getPackageManager().canRequestPackageInstalls()){
                activity.startActivityForResult(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:"+activity.getPackageName())),VaultActivity.INSTALL_PERMISSION);
                return;
            }
            Uri uri=downloads.getUriForDownloadedFile(download);
            if(uri==null)throw new IOException();
            activity.startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(uri,"application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
        }catch(Exception e){failed();}
    }
    void permissionReturned(){
        if(status.equals("ready") && activity.getPackageManager().canRequestPackageInstalls())openInstaller();
    }
    void resume(){resumed=true;poll.run();if(prompt && status.equals("available"))emit(status);}
    void pause(){resumed=false;ui.removeCallbacks(poll);}
    void destroy(){pause();}
}
