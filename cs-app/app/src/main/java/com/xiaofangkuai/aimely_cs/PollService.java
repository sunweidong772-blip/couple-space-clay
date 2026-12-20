package com.xiaofangkuai.aimely_cs;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.IBinder;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.HashSet;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
public class PollService extends Service {
    private volatile boolean run = true;
    private Thread thread;
    @Override public IBinder onBind(Intent i) { return null; }
    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(
            new NotificationChannel("cs", "Aimely客服提醒", NotificationManager.IMPORTANCE_HIGH));
        Notification n = new Notification.Builder(this, "cs")
            .setSmallIcon(android.R.drawable.ic_dialog_email)
            .setContentTitle("Aimely客服在线提醒中")
            .setContentText("有新会话会第一时间通知你")
            .setOngoing(true).build();
        try {
            if (Build.VERSION.SDK_INT >= 34)
                startForeground(1314, n, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
            else startForeground(1314, n);
        } catch (Exception ignored) {
            // 进不了前台立刻停自己, 否则系统延迟杀进程连客服 App 一起退
            stopSelf();
            return START_NOT_STICKY;
        }
        if (thread == null || !thread.isAlive()) {
            thread = new Thread(this::loop); thread.start();
        }
        return START_STICKY;
    }
    private void loop() {
        while (run) {
            try { poll(); Thread.sleep(4000); } catch (Exception e) {
                try { Thread.sleep(4000); } catch (Exception ignored) {}
            }
        }
    }
    private void poll() throws Exception {
        SharedPreferences p = getSharedPreferences("cs", MODE_PRIVATE);
        String token = p.getString("token", "");
        if (token == null || token.isEmpty()) return;
        HttpURLConnection c = (HttpURLConnection) new URL(
            "https://jduouhfpbcocthcgrvhd.supabase.co/functions/v1/studio-support/console/sessions").openConnection();
        c.setRequestProperty("Authorization", "Bearer " + token);
        c.setConnectTimeout(10000); c.setReadTimeout(10000);
        if (c.getResponseCode() != 200) return;
        BufferedReader r = new BufferedReader(new InputStreamReader(c.getInputStream(), "UTF-8"));
        StringBuilder sb = new StringBuilder(); String line;
        while ((line = r.readLine()) != null) sb.append(line);
        String body = sb.toString();
        Set<String> seen = new HashSet<>(p.getStringSet("seen", new HashSet<>()));
        boolean first = !p.getBoolean("seeded", false);
        Matcher m = Pattern.compile("\"code\":\"(S-[A-Z0-9]{6})\"[^}]*?\"humanStatus\":\"human\"").matcher(body);
        Set<String> now = new HashSet<>();
        while (m.find()) {
            String code = m.group(1); now.add(code);
            if (!first && !seen.contains(code)) notifyNew(code);
        }
        p.edit().putStringSet("seen", now).putBoolean("seeded", true).apply();
    }
    private void notifyNew(String code) {
        Intent i = new Intent(this, MainActivity.class);
        PendingIntent pi = PendingIntent.getActivity(this, code.hashCode(), i,
            PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification n = new Notification.Builder(this, "cs")
            .setSmallIcon(android.R.drawable.ic_dialog_email)
            .setContentTitle("Aimely客服：有新会话")
            .setContentText("会话 " + code + " 等待接待，点开处理")
            .setContentIntent(pi).setAutoCancel(true).setDefaults(Notification.DEFAULT_ALL).setVibrate(new long[]{0,300,150,300}).build();
        ((NotificationManager) getSystemService(NOTIFICATION_SERVICE)).notify(code.hashCode(), n);
    }
    @Override public void onDestroy() { run = false; super.onDestroy(); }
}
