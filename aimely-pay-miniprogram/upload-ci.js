// miniprogram-ci 上传体验版（开发版本）+ 生成预览二维码。不提审、不发布。
const ci = require('miniprogram-ci');
const path = require('path');

(async () => {
  const project = new ci.Project({
    appid: 'wxdeba6931130eaed3',
    type: 'miniProgram',
    projectPath: __dirname,
    privateKeyPath: path.join(process.env.RUNNER_TEMP, 'private.key'),
    ignores: ['node_modules/**/*', 'upload-ci.js'],
  });
  const version = process.env.VERSION || '1.1.2';
  const desc = process.env.DESC || '虚拟支付全终端：iOS隐藏体验档默认初心月，支付文案与虚拟支付一致';
  const setting = { es6: true, minify: true, minifyJS: true, minifyWXML: true, minifyWXSS: true };

  console.log('uploading version', version, desc);
  const uploadResult = await ci.upload({
    project,
    version,
    desc,
    setting,
    robot: 1,
    onProgressUpdate: (task) => console.log(task._status || '', task.message || ''),
  });
  console.log('UPLOAD_OK', JSON.stringify(uploadResult));

  try {
    const previewResult = await ci.preview({
      project,
      desc,
      setting,
      robot: 1,
      qrcodeFormat: 'image',
      qrcodeOutputDest: path.join(process.cwd(), 'preview-qr.png'),
      pagePath: 'pages/order/order',
      searchQuery: 'plan=month',
    });
    console.log('PREVIEW_OK', JSON.stringify(previewResult));
  } catch (e) {
    console.log('PREVIEW_FAIL', e.message);
  }
})().catch((e) => {
  console.error('UPLOAD_FAIL', e.message);
  process.exit(1);
});
