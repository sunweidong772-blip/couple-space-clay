# 蓝奏云自动上传（一次性配置）

以后每打包发版（APK 提交到 `docs/download/`），GitHub Actions 会自动把最新 APK
传到蓝奏云、设固定提取码 **aimely**，并把分享链接写回 `docs/lanzou-latest.json`，
主页自动显示蓝奏云下载行。不用再手动上传、发链接。

## 一次性：把登录 cookie 粘进 GitHub Secrets

蓝奏云没有官方 API，靠网页登录 cookie。cookie 只粘进 GitHub Secrets，
**不要发聊天、不要发邮箱、不要写进任何文件**。

1. 电脑浏览器登录蓝奏云：https://pc.woozooo.com
2. 按 F12 打开开发者工具 →「应用/Application」→「Cookie」：
   - 在 `woozooo.com` 下复制 `ylogin` 的值
   - 在 `pc.woozooo.com` 下复制 `phpdisk_info` 的值
3. 打开仓库 https://github.com/sunweidong772-blip/couple-space-clay
   → Settings → Secrets and variables → Actions → New repository secret，建两个：
   - `LANZOU_ID` = 刚才的 `ylogin` 值
   - `LANZOU_PSD` = 刚才的 `phpdisk_info` 值
4. 回到仓库 Actions 页 →「Upload APK to Lanzou」→ Run workflow，
   这次会把当前最新版（v1.5.76）实传一次验证；成功后主页出现蓝奏云行。

## 过期了怎么办

cookie 不是永久的（约几周到几个月）。过期后该工作流会失败并提示 cookie 过期，
打包发版本身不受影响；重新登录蓝奏云、按上面步骤更新两个 Secret，
再 Run workflow 一次即可补传最新版。

## 说明

- 固定提取码 `aimely`，写在 `.github/workflows/upload-lanzou.yml` 的
  `LANZOU_SHARE_PWD`，改码改这一处即可（2–6 位字母数字）。
- 同版本同文件不重复上传；蓝奏云已有同名文件时复用并重置提取码。
- 上传到蓝奏云根目录；想放文件夹，在工作流里加 `LANZOU_FOLDER_ID` 环境变量。
