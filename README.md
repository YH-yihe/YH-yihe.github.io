一个由Ai生成异合工作室官方网站  
链接直达[yhyihe.de5.net](https://yhyihe.de5.net)

## 图床

登录后可从全站顶部导航进入 `image-host/index.html`，上传图片并复制公开直链。

- 每位用户最多保存 10 张图片，单张不超过 2MB。
- 支持 JPG、PNG、GIF、WebP、AVIF。
- 图片保存在 Supabase Storage 的公开 `image-host` 存储桶中，按用户 UUID 分目录。
- 每张图片都可复制公开直链、打开原图或直接下载。
- 删除图片后，公开链接会失效，同时释放该用户的图床额度。

首次部署时，请在 Supabase 控制台的 SQL Editor 中执行
`supabase-image-host-setup.sql`。脚本会创建存储桶、访问策略和数据库端的用户额度校验；
文件大小与类型由存储桶限制在 Storage API 端校验。脚本不会对 `storage.objects`
创建索引或触发器，可重复执行。
