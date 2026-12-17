// 自动检查更新: 国内免 VPN 多源查版本(Supabase/镜像/jsDelivr), 有新版 App 内镜像直下 APK
// 并拉起安装, 不跳 GitHub 页面; Web/失败时用浏览器直下 APK 文件链接兜底。
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import 'download_store.dart';

const appVersion = '1.5.23';
const appBuild = 33;
// 国内免 VPN 多源: Supabase RPC(主, App 本就连它) -> GitHub 加速镜像 -> jsDelivr -> 直连兜底
const _supabaseUrl = 'https://jduouhfpbcocthcgrvhd.supabase.co';
const _supabaseKey = 'sb_publishable_8Bfuno5NA5yiZwVbQBU6Hw_3uJ10yg6';
const _versionUrls = [
  'https://gcore.jsdelivr.net/gh/sunweidong772-blip/couple-space-clay@main/version.json',
  'https://fastly.jsdelivr.net/gh/sunweidong772-blip/couple-space-clay@main/version.json',
  'https://cdn.jsdelivr.net/gh/sunweidong772-blip/couple-space-clay@main/version.json',
  'https://xsadwsd.kdns.fr/https://raw.githubusercontent.com/sunweidong772-blip/couple-space-clay/main/version.json',
  'https://fastgit.cc/https://raw.githubusercontent.com/sunweidong772-blip/couple-space-clay/main/version.json',
  'https://raw.githubusercontent.com/sunweidong772-blip/couple-space-clay/main/version.json',
];
// APK 下载加速镜像前缀(实测可下), 直连放最后兜底
// 2026-12-17 实测: gh-proxy.com 高峰会卡到 KB 级甚至 30 秒 0 字节, 降为靠后兜底;
// xsadwsd/tvv/fastgit/ednovas 同测 8MB 均约 1.2-1.6MB/s, 排前面多源轮换
const _apkMirrors = [
  'https://xsadwsd.kdns.fr/',
  'https://tvv.tw/',
  'https://fastgit.cc/',
  'https://github.ednovas.xyz/',
  'https://gh-proxy.com/',
  '',
];

Future<Map<String, dynamic>?> _fetchVersion() async {
  // 1) Supabase RPC get_app_version
  try {
    final r = await http
        .post(Uri.parse('$_supabaseUrl/rest/v1/rpc/get_app_version'),
            headers: {
              'apikey': _supabaseKey,
              'Authorization': 'Bearer $_supabaseKey',
              'Content-Type': 'application/json',
            },
            body: '{}')
        .timeout(const Duration(seconds: 6));
    if (r.statusCode == 200) {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map<String, dynamic> && j['build'] != null) return j;
    }
  } catch (_) {}
  // 2) version.json 多源并行竞速, 谁先回用谁, 带时间戳防缓存
  final bust = DateTime.now().millisecondsSinceEpoch;
  Future<Map<String, dynamic>?> one(String u) async {
    try {
      final r = await http
          .get(Uri.parse('$u?t=$bust'))
          .timeout(const Duration(seconds: 6));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map<String, dynamic> && j['build'] != null) return j;
    } catch (_) {}
    return null;
  }

  final results = await Future.wait(_versionUrls.map(one));
  // 取 build 最大的一份, 防某个 CDN 缓存还是旧版
  Map<String, dynamic>? best;
  for (final j in results) {
    if (j == null) continue;
    if (best == null ||
        ((j['build'] as num?)?.toInt() ?? 0) >
            ((best['build'] as num?)?.toInt() ?? 0)) {
      best = j;
    }
  }
  return best;
}

List<String> _downloadCandidates(Map<String, dynamic> j) {
  final urls = <String>[];
  final list = j['downloadUrls'];
  if (list is List) {
    for (final e in list) {
      if ('$e'.isNotEmpty) urls.add('$e');
    }
  }
  final single = '${j['downloadUrl'] ?? ''}';
  if (single.isNotEmpty && !urls.contains(single)) urls.add(single);
  final out = <String>[];
  void add(String c) {
    if (!out.contains(c)) out.add(c);
  }

  for (final u in urls) {
    final alreadyMirrored =
        _apkMirrors.any((m) => m.isNotEmpty && u.startsWith(m)) ||
            u.contains('gh-proxy.') ||
            u.contains('gh.ddlc.top');
    if (alreadyMirrored) {
      add(u); // 已带镜像前缀, 别再套一层(旧版双层镜像白等好几秒)
    } else if (u.contains('github.com/')) {
      for (final m in _apkMirrors) {
        add('$m$u');
      }
    } else {
      add(u);
    }
  }
  return out;
}

bool _checking = false;
bool _promptShowing = false;
int _promptedBuild = 0;
DateTime? _lastAutoCheck;

/// 打开 App / 切回前台自动检查: 同一新版同一次运行只弹一次, 自动检查最密 10 分钟一次
Future<void> checkUpdate(BuildContext context, {bool manual = false}) async {
  if (_checking || _promptShowing) return;
  if (!manual && _lastAutoCheck != null &&
      DateTime.now().difference(_lastAutoCheck!) <
          const Duration(minutes: 10)) {
    return;
  }
  _checking = true;
  if (!manual) _lastAutoCheck = DateTime.now();
  try {
    await _checkUpdateInner(context, manual: manual);
  } finally {
    _checking = false;
  }
}

Future<void> _checkUpdateInner(BuildContext context,
    {bool manual = false}) async {
  try {
    final j = await _fetchVersion();
    if (j == null) throw Exception('all version sources failed');
    final latestBuild = (j['build'] as num?)?.toInt() ?? 0;
    final latestVersion = '${j['version'] ?? ''}';
    final changelog = '${j['changelog'] ?? ''}';
    final downloadUrls = _downloadCandidates(j);
    if (!context.mounted) return;
    if (!manual && latestBuild == _promptedBuild) return;
    if (latestBuild <= appBuild || latestVersion == appVersion) {
      if (manual) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已经是最新版啦 v$appVersion')),
        );
      }
      return;
    }
    _promptedBuild = latestBuild;
    _promptShowing = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('发现新版本 v$latestVersion'),
        content: SingleChildScrollView(
          child: Text(
            '${changelog.isEmpty ? '有新版本可以更新啦' : changelog}\n\n安装说明：Aimely 还没上架应用商店，安装时手机可能提示「未验证 / 有风险」甚至报毒，这是未上架应用的正常提示，不是真有病毒。点「继续安装 / 仍要安装」即可；若被拦截，在设置里允许浏览器或 Aimely「安装应用」，或暂时关闭「纯净模式」后再装。请只从产品主页和官方 QQ 群下载，别用来路不明的安装包。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('稍后再说'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _downloadAndInstall(context, downloadUrls);
            },
            child: const Text('下载更新'),
          ),
          ],
        ),
      );
    } finally {
      _promptShowing = false;
    }
  } catch (_) {
    if (manual && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('检查更新失败，稍后再试')),
      );
    }
  }
}

/// App 内直下 APK 文件(带进度), 下完拉起系统安装; 不打开 GitHub 页面。
Future<void> _downloadAndInstall(
    BuildContext context, List<String> downloadUrls) async {
  final progress = ValueNotifier<double?>(null);
  var cancelled = false;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('正在下载更新'),
      content: ValueListenableBuilder<double?>(
        valueListenable: progress,
        builder: (_, v, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(value: v),
            const SizedBox(height: 12),
            Text(v == null
                ? '连接中…'
                : '已下载 ${(v * 100).round()}%，下完自动打开安装'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            cancelled = true;
            Navigator.pop(ctx);
          },
          child: const Text('取消'),
        ),
      ],
    ),
  );
  final downloadUrl = downloadUrls.isEmpty ? '' : downloadUrls.first;
  try {
    List<int>? chunks;
    Object? lastErr;
    for (final url in downloadUrls) {
      if (cancelled) return;
      progress.value = null;
      try {
        final client = http.Client();
        final req = http.Request('GET', Uri.parse(url));
        final resp = await client
            .send(req)
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode != 200) {
          client.close();
          throw Exception('http ${resp.statusCode}');
        }
        final total = resp.contentLength ?? 0;
        final buf = <int>[];
        final sw = Stopwatch()..start();
        var lastBytes = 0;
        var lastCheck = 0;
        await for (final chunk in resp.stream.timeout(
            const Duration(seconds: 15))) {
          if (cancelled) {
            client.close();
            return;
          }
          buf.addAll(chunk);
          if (total > 0) progress.value = buf.length / total;
          // 慢速看门狗: 每 6 秒看一次, 低于约 80KB/s 就掐掉换下一条线路,
          // 不再在一条 KB 级线路上干等到天荒地老
          final sec = sw.elapsed.inSeconds;
          if (sec - lastCheck >= 6) {
            final rate = (buf.length - lastBytes) / (sec - lastCheck);
            lastBytes = buf.length;
            lastCheck = sec;
            if (rate < 80 * 1024 && (total == 0 || buf.length < total * 0.9)) {
              client.close();
              throw Exception('too slow ${rate.round()} B/s, switch mirror');
            }
          }
        }
        client.close();
        if (buf.length < 1024 * 1024) throw Exception('file too small');
        chunks = buf;
        break;
      } catch (e) {
        lastErr = e; // 换下一个镜像继续
      }
    }
    if (chunks == null) throw lastErr ?? Exception('download failed');
    final path = await saveApkBytes(Uint8List.fromList(chunks));
    if (!context.mounted) return;
    Navigator.of(context).pop(); // 关进度框
    if (path == null) {
      // Web 等平台: 浏览器直下 APK 文件
      await launchUrl(Uri.parse(downloadUrl),
          mode: LaunchMode.externalApplication);
      return;
    }
    final result = await OpenFilex.open(path,
        type: 'application/vnd.android.package-archive');
    if (result.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('安装没拉起来，请允许 Aimely 安装应用后重试')),
      );
    }
  } catch (_) {
    if (!context.mounted || cancelled) return;
    Navigator.of(context).pop();
    // 兜底: 浏览器直下 APK 文件链接(不是 GitHub 发布页)
    await launchUrl(Uri.parse(downloadUrl),
        mode: LaunchMode.externalApplication);
  }
}
