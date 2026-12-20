一个由Ai生成异合工作室官方网站  
链接直达[yhyihe.de5.net](https://yhyihe.de5.net)

## 图床

登录后可从全站顶部导航进入 `image-host/index.html`，上传图片并复制公开直链。

- 每位用户最多保存 10 张图片，单张不超过 2MB。
- 支持 JPG、PNG、GIF、WebP、AVIF。
- 图片保存在 Supabase Storage 的公开 `image-host` 存储桶中，按用户 UUID 分目录。
- 删除图片后，公开链接会失效，同时释放该用户的图床额度。

首次部署时，请在 Supabase 控制台的 SQL Editor 中执行
`supabase-image-host-setup.sql`。脚本会创建存储桶、访问策略，以及数据库端的用户额度与文件大小校验；
仅靠前端校验无法阻止绕过页面的上传。
