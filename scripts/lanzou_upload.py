#!/usr/bin/env python3
"""Aimely 发版后自动上传最新 APK 到蓝奏云（cookie 登录，固定提取码）。

只用 Python 标准库，不装第三方包：登录 cookie 只经环境变量传入，
绝不打印、绝不写进仓库。上传成功后把分享链接写入 docs/lanzou-latest.json，
主页据此渲染蓝奏云下载行；值班员/推送同步读同一个文件。

环境变量：
  LANZOU_ID    蓝奏云 cookie ylogin 的值（GitHub Secret）
  LANZOU_PSD   蓝奏云 cookie phpdisk_info 的值（GitHub Secret）
  LANZOU_SHARE_PWD  固定提取码，默认 aimely（2-6 位）
  LANZOU_FOLDER_ID  目标文件夹 id，默认 -1（根目录）

退出码：0 成功/已是最新/未配置 Secret 跳过；1 上传或校验失败（cookie 过期等）。
"""
import glob
import hashlib
import html
import json
import os
import re
import sys
import urllib.parse
import urllib.request
import uuid
from datetime import datetime, timezone

BASE = "https://pc.woozooo.com"
DOUPLOAD = BASE + "/doupload.php"
HTML5UP = BASE + "/html5up.php"
UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_JSON = os.path.join(ROOT, "docs", "lanzou-latest.json")


def clean_cookie_value(v, name):
    v = (v or "").strip().strip('"').strip("'")
    if v.lower().startswith(name + "="):
        v = v[len(name) + 1:].strip()
    return v.split(";")[0].strip()


YLOGIN = clean_cookie_value(os.environ.get("LANZOU_ID"), "ylogin")
PHPDISK = clean_cookie_value(os.environ.get("LANZOU_PSD"), "phpdisk_info")
SHARE_PWD = (os.environ.get("LANZOU_SHARE_PWD") or "aimely").strip()
FOLDER_ID = (os.environ.get("LANZOU_FOLDER_ID") or "-1").strip()


def headers(extra=None):
    h = {
        "User-Agent": UA,
        "Cookie": f"ylogin={YLOGIN}; phpdisk_info={PHPDISK}",
        "Referer": BASE + "/mydisk.php",
        "Origin": BASE,
        "X-Requested-With": "XMLHttpRequest",
    }
    if extra:
        h.update(extra)
    return h


def post_form(fields, timeout=60):
    data = urllib.parse.urlencode(fields).encode()
    req = urllib.request.Request(
        DOUPLOAD, data=data, method="POST",
        headers=headers({"Content-Type": "application/x-www-form-urlencoded; charset=UTF-8"}))
    with urllib.request.urlopen(req, timeout=timeout) as r:
        body = r.read().decode("utf-8", "replace")
    try:
        return json.loads(body)
    except json.JSONDecodeError:
        raise RuntimeError(f"蓝奏云接口返回非 JSON（多半 cookie 过期跳登录页）: {body[:120]!r}")


def list_files(folder_id):
    """task=5 分页列文件；cookie 失效时 zt!=1 或返回登录页。"""
    files, page = [], 1
    while page <= 20:
        res = post_form({"task": "5", "folder_id": folder_id, "pg": str(page)})
        if res.get("zt") != 1:
            raise RuntimeError(f"列文件失败 zt={res.get('zt')} info={res.get('info')!r}"
                               "（cookie 可能已过期，重新粘贴 LANZOU_ID/LANZOU_PSD）")
        text = res.get("text") or []
        if not text:
            break
        files.extend(text)
        page += 1
    return files


def upload_file(path, folder_id):
    name = os.path.basename(path)
    boundary = "----AimelyLanzou" + uuid.uuid4().hex
    head = b""
    fields = (("task", "1"), ("vie", "2"), ("ve", "2"), ("id", "WU_FILE_0"),
              ("name", name), ("type", "application/octet-stream"),
              ("size", str(os.path.getsize(path))), ("folder_id_bb_n", folder_id))
    for k, v in fields:
        head += (f"--{boundary}\r\nContent-Disposition: form-data; "
                 f"name=\"{k}\"\r\n\r\n{v}\r\n").encode()
    head += (f"--{boundary}\r\nContent-Disposition: form-data; "
             f"name=\"upload_file\"; filename=\"{name}\"\r\n"
             "Content-Type: application/octet-stream\r\n\r\n").encode()
    tail = f"\r\n--{boundary}--\r\n".encode()
    data = open(path, "rb").read()
    req = urllib.request.Request(
        HTML5UP, data=head + data + tail, method="POST",
        headers=headers({"Content-Type": f"multipart/form-data; boundary={boundary}"}))
    with urllib.request.urlopen(req, timeout=600) as r:
        body = r.read().decode("utf-8", "replace")
    try:
        res = json.loads(body)
    except json.JSONDecodeError:
        raise RuntimeError(f"上传返回非 JSON: {body[:160]!r}")
    if res.get("zt") != 1 or not res.get("text"):
        raise RuntimeError(f"上传失败 zt={res.get('zt')} info={res.get('info')!r}")
    return str(res["text"][0]["id"])


def set_share_pwd(file_id, pwd):
    # task=23 设置文件提取码：shows=1 开启，shownames 为提取码
    res = post_form({"task": "23", "file_id": file_id, "shows": "1", "shownames": pwd})
    if res.get("zt") != 1:
        raise RuntimeError(f"设置提取码失败 zt={res.get('zt')} info={res.get('info')!r}")


def share_info(file_id):
    res = post_form({"task": "22", "file_id": file_id})
    if res.get("zt") != 1 or not isinstance(res.get("info"), dict):
        raise RuntimeError(f"取分享信息失败 zt={res.get('zt')} info={res.get('info')!r}")
    info = res["info"]
    domain = (info.get("is_newd") or "").rstrip("/")
    fid = info.get("f_id") or ""
    if not domain or not fid:
        raise RuntimeError(f"分享信息缺域名/文件码: {info!r}")
    if not domain.startswith("http"):
        domain = "https://" + domain
    return f"{domain}/{fid}", (info.get("pwd") or "")


def latest_apk():
    def key(p):
        m = re.search(r"v(\d+)\.(\d+)\.(\d+)\.apk$", p)
        return tuple(int(x) for x in m.groups()) if m else (0, 0, 0)
    apks = sorted(glob.glob(os.path.join(ROOT, "docs", "download", "*.apk")), key=key)
    if not apks:
        raise RuntimeError("docs/download 下没有 APK")
    return apks[-1]


def main():
    if not YLOGIN or not PHPDISK:
        print("::notice::LANZOU_ID/LANZOU_PSD Secret 未配置，跳过蓝奏云上传"
              "（按 scripts/README-lanzou.md 粘贴后手动 Run workflow 即可补传）")
        return 0
    if not re.fullmatch(r"[A-Za-z0-9]{2,6}", SHARE_PWD):
        print(f"提取码 {SHARE_PWD!r} 不合法：文件提取码须 2-6 位字母数字")
        return 1

    path = latest_apk()
    name = os.path.basename(path)
    m = re.search(r"v(\d+\.\d+\.\d+)\.apk$", name)
    version = m.group(1) if m else ""
    data = open(path, "rb").read()
    sha = hashlib.sha256(data).hexdigest()
    print(f"最新 APK: {name} ({len(data)} bytes) sha256={sha[:16]}...")

    if os.path.exists(OUT_JSON):
        try:
            old = json.load(open(OUT_JSON))
            if old.get("version") == version and old.get("sha256") == sha and old.get("url"):
                print(f"docs/lanzou-latest.json 已是 v{version} 同一文件，跳过重复上传: {old['url']}")
                return 0
        except Exception:
            pass

    files = list_files(FOLDER_ID)
    existing = None
    for f in files:
        fname = html.unescape(str(f.get("name_all") or f.get("name") or ""))
        if fname == name:
            existing = str(f.get("id"))
            break
    if existing:
        file_id = existing
        print(f"蓝奏云已有同名文件 id={file_id}，复用不重复上传")
    else:
        file_id = upload_file(path, FOLDER_ID)
        print(f"上传成功 file_id={file_id}")

    set_share_pwd(file_id, SHARE_PWD)
    url, pwd = share_info(file_id)
    if pwd != SHARE_PWD:
        raise RuntimeError(f"提取码校验不一致：期望 {SHARE_PWD}，实际 {pwd!r}")
    print(f"分享链接: {url} 提取码: {pwd}")

    payload = {
        "version": version,
        "file": name,
        "url": url,
        "pwd": pwd,
        "size": len(data),
        "sha256": sha,
        "uploaded_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    with open(OUT_JSON, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    print("已写入 docs/lanzou-latest.json")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        print(f"蓝奏云自动上传失败: {e}")
        sys.exit(1)
