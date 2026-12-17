// 自动检查更新: 启动时查仓库 version.json, 有新版在 App 内直下 APK 文件
// 并拉起安装, 不跳 GitHub 页面; Web/失败时用浏览器直下 APK 文件链接兜底。
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import 'download_store.dart';

const appVersion = '1.5.8';
const appBuild = 18;
const _versionUrl =
    'https://raw.githubusercontent.com/sunweidong772-blip/couple-space-clay/main/version.json';

Future<void> checkUpdate(BuildContext context, {bool manual = false}) async {
  try {
    final r = await http
        .get(Uri.parse(_versionUrl))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw Exception('http ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final latestBuild = (j['build'] as num?)?.toInt() ?? 0;
    final latestVersion = '${j['version'] ?? ''}';
    final changelog = '${j['changelog'] ?? ''}';
    final downloadUrl = '${j['downloadUrl'] ?? ''}';
    if (!context.mounted) return;
    if (latestBuild <= appBuild || latestVersion == appVersion) {
      if (manual) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已经是最新版啦 v$appVersion')),
        );
      }
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('发现新版本 v$latestVersion'),
        content: Text(changelog.isEmpty ? '有新版本可以更新啦' : changelog),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('稍后再说'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _downloadAndInstall(context, downloadUrl);
            },
            child: const Text('下载更新'),
          ),
        ],
      ),
    );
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
    BuildContext context, String downloadUrl) async {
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
  try {
    final client = http.Client();
    final req = http.Request('GET', Uri.parse(downloadUrl));
    final resp = await client.send(req);
    if (resp.statusCode != 200) throw Exception('http ${resp.statusCode}');
    final total = resp.contentLength ?? 0;
    final chunks = <int>[];
    await for (final chunk in resp.stream) {
      if (cancelled) {
        client.close();
        return;
      }
      chunks.addAll(chunk);
      if (total > 0) progress.value = chunks.length / total;
    }
    client.close();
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
