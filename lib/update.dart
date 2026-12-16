// 自动检查更新: 启动时查仓库 version.json, 有新版弹窗跳浏览器下载 APK
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const appVersion = '1.5.4';
const appBuild = 14;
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
    if (latestBuild <= appBuild) {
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
        content: Text(changelog.isEmpty ? '有新版本可以更新啦～' : changelog),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('稍后再说'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final uri = Uri.tryParse(downloadUrl);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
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
