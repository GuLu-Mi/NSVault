package app.nsvault.android;

import android.content.Context;
import android.os.Build;
import android.webkit.JavascriptInterface;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.net.*;

import org.json.JSONObject;

final class LocalSync {
    private final VaultActivity owner;
    private final java.util.concurrent.ExecutorService queue=java.util.concurrent.Executors.newSingleThreadExecutor();
    private Process process;
    private BufferedReader output;
    private BufferedWriter input;
    LocalSync(VaultActivity owner){ this.owner=owner; }
    @JavascriptInterface public void request(String payload){
        queue.execute(()->owner.callback("vaultSyncReply",exchange(payload)));
    }
    JSONObject albumFile(String game, String hash) throws Exception {
        JSONObject item = new JSONObject().put("Game", game).put("Hash", hash);
        JSONObject media = new JSONObject().put("Op", "path").put("Item", item);
        String payload = new JSONObject().put("Op", "album").put("Media", media).toString();
        String reply = queue.submit(() -> exchange(payload)).get(8, java.util.concurrent.TimeUnit.SECONDS);
        return new JSONObject(reply).getJSONObject("Media");
    }
    private String exchange(String payload) {
        try{
            if(process==null){
                String exe=new File(owner.getApplicationInfo().nativeLibraryDir,"libvaultsync.so").getPath();
                process=new ProcessBuilder(exe,new File(owner.getFilesDir(),"sync").getPath(),Build.MODEL).start();
                output=new BufferedReader(new InputStreamReader(process.getInputStream(),StandardCharsets.UTF_8));
                input=new BufferedWriter(new OutputStreamWriter(process.getOutputStream(),StandardCharsets.UTF_8));
            }
            if(payload.indexOf('\n')>=0)throw new IOException();
            JSONObject command=new JSONObject(payload);
            if("invite".equals(command.optString("Op"))){
                android.net.ConnectivityManager cm=(android.net.ConnectivityManager)owner.getSystemService(Context.CONNECTIVITY_SERVICE);
                android.net.LinkProperties lp=cm.getLinkProperties(cm.getActiveNetwork());
                if(lp!=null)for(android.net.LinkAddress la:lp.getLinkAddresses()){
                    InetAddress ip=la.getAddress();
                    if(ip instanceof Inet4Address && ip.isSiteLocalAddress()){command.put("LocalIP",ip.getHostAddress());break;}
                }
            }
            input.write(command.toString());input.newLine();input.flush();
            String reply=output.readLine();if(reply==null)throw new IOException();
            return reply;
        }catch(Exception ex){
            if(process!=null)process.destroy();
            process=null;
            return "{\"error\":\"offline\"}";
        }
    }
    void close(){queue.execute(()->{if(process!=null)process.destroy();});queue.shutdown();}
}
