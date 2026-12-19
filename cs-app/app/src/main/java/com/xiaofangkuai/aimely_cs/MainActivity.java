package com.xiaofangkuai.aimely_cs;
import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.Bundle;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
public class MainActivity extends Activity {
    private WebView web;
    public class Bridge {
        @JavascriptInterface public void saveToken(String token) {
            SharedPreferences p = getSharedPreferences("cs", MODE_PRIVATE);
            p.edit().putString("token", token == null ? "" : token).apply();
            if (token != null && !token.isEmpty()) startPoll();
        }
    }
    private void startPoll() {
        Intent i = new Intent(this, PollService.class);
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i); else startService(i);
    }
    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        if (Build.VERSION.SDK_INT >= 33) requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"}, 1);
        web = new WebView(this);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true); s.setDomStorageEnabled(true);
        web.setWebViewClient(new WebViewClient());
        web.addJavascriptInterface(new Bridge(), "AimelyCS");
        setContentView(web);
        web.loadUrl("https://sunweidong772-blip.github.io/couple-space-clay/cs-console.html?v=170");
        String token = getSharedPreferences("cs", MODE_PRIVATE).getString("token", "");
        if (token != null && !token.isEmpty()) startPoll();
    }
    @Override public void onBackPressed() { if (web.canGoBack()) web.goBack(); else super.onBackPressed(); }
}
