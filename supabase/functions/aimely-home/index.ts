// Aimely 主页国内线路: 转发 Supabase 存储桶 aimely/ 下的主页文件
// 存储直链会把 HTML 强制 text/plain 无法渲染, 这里按扩展名回正确 Content-Type
const BASE =
  "https://jduouhfpbcocthcgrvhd.supabase.co/storage/v1/object/public/downloads/aimely/";
const TYPES: Record<string, string> = {
  html: "text/html; charset=utf-8",
  png: "image/png",
  jpg: "image/jpeg",
  json: "application/json; charset=utf-8",
};
const ALLOWED = new Set([
  "index.html",
  "privacy.html",
  "icon.png",
  "lanzou-latest.json",
  "shots/checkin-crop.jpg",
  "shots/checkin.jpg",
  "shots/home-crop.jpg",
  "shots/home.jpg",
  "shots/movie-crop.jpg",
  "shots/movie.jpg",
]);

Deno.serve(async (req) => {
  const url = new URL(req.url);
  let path = url.pathname.replace(/^.*\/aimely-home\/?/, "");
  if (!path) path = "index.html";
  path = decodeURIComponent(path);
  if (!ALLOWED.has(path)) {
    return new Response("not found", { status: 404 });
  }
  const upstream = await fetch(BASE + path);
  if (!upstream.ok) {
    return new Response("upstream " + upstream.status, { status: 502 });
  }
  const ext = path.split(".").pop() ?? "";
  return new Response(upstream.body, {
    status: 200,
    headers: {
      "Content-Type": TYPES[ext] ?? "application/octet-stream",
      "Cache-Control": "public, max-age=300",
    },
  });
});
