package com.xiaofangkuai.aimely_cs;
import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.Bundle;
import android.webkit.JavascriptInterface;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;
public class MainActivity extends Activity {
    private WebView web;
    // 手机端进不去多半是 GitHub Pages 国内打不开白屏:
    // GitHub 主线路 + fastgit 镜像兜底, 失败自动换线
    // (Supabase 存储会把 HTML 强制纯文本显示源码, 不能用)
    private final String[] sources = {
        "https://sunweidong772-blip.github.io/couple-space-clay/cs-console.html",
        "https://fastgit.cc/https://sunweidong772-blip.github.io/couple-space-clay/cs-console.html"
    };
    private int srcIdx = 0;
    private boolean pageOk = false;
    public class Bridge {
        @JavascriptInterface public void saveToken(String token) {
            SharedPreferences p = getSharedPreferences("cs", MODE_PRIVATE);
            p.edit().putString("token", token == null ? "" : token).apply();
            if (token != null && !token.isEmpty()) startPoll();
        }
        @JavascriptInterface public void retry() {
            runOnUiThread(() -> { srcIdx = 0; loadSource(); });
        }
    }
    private void startPoll() {
        // 后台启动前台服务被系统拦时绝不能闪退
        try {
            Intent i = new Intent(this, PollService.class);
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(i); else startService(i);
        } catch (Exception ignored) {}
    }
    private void loadSource() {
        pageOk = false;
        web.loadUrl(sources[srcIdx] + "?v=191&t=" + System.currentTimeMillis());
    }
    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        if (Build.VERSION.SDK_INT >= 33) requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"}, 1);
        web = new WebView(this);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true); s.setDomStorageEnabled(true);
        s.setCacheMode(WebSettings.LOAD_NO_CACHE);
        web.setWebViewClient(new WebViewClient() {
            @Override public void onPageFinished(WebView v, String url) {
                if (url != null && url.contains("cs-console")) pageOk = true;
            }
            @Override public void onReceivedError(WebView v, WebResourceRequest req, WebResourceError err) {
                if (req == null || !req.isForMainFrame()) return;
                if (srcIdx + 1 < sources.length) {
                    srcIdx++;
                    Toast.makeText(MainActivity.this, "当前线路打不开，自动换一条…", Toast.LENGTH_SHORT).show();
                    loadSource();
                } else if (!pageOk) {
                    String html = "<html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'></head>"
                        + "<body style='font-family:sans-serif;text-align:center;padding:60px 24px;color:#172033'>"
                        + "<h2>Aimely 客服工作台</h2><p>网络没连上工作台，检查网络后重试。</p>"
                        + "<button onclick='AimelyCS.retry()' style='font-size:16px;padding:12px 32px;border:0;border-radius:10px;background:#2563eb;color:#fff'>重新加载</button>"
                        + "</body></html>";
                    v.loadDataWithBaseURL(null, html, "text/html", "utf-8", null);
                }
            }
        });
        web.addJavascriptInterface(new Bridge(), "AimelyCS");
        setContentView(web);
        loadSource();
        String token = getSharedPreferences("cs", MODE_PRIVATE).getString("token", "");
        if (token != null && !token.isEmpty()) startPoll();
    }
    @Override public void onBackPressed() { if (web.canGoBack()) web.goBack(); else super.onBackPressed(); }
}
