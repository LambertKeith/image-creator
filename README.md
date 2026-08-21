# PardxImage

PardxImage 是一个 macOS 本地优先的图片生产工具。它只要求配置一个服务地址和一个 API Key，并支持：

- GPT Image 2
- Gemini 2.5 Flash Image
- Gemini 3 Pro Image
- Gemini 3.1 Flash Image

## 功能

- 单图生成，支持多个生成任务并行等待与自动归档
- 图生图 / 二次创作：可上传 PNG、JPEG、WebP 参考图
- 模型感知参数：GPT 使用画布规格、图像质量和背景；Gemini 使用画面比例与输出分辨率
- 本地历史作品库、载入旧作品继续生成、图片导出
- 结果预览支持单击放大、鼠标拖拽平移、滚轮缩放和双击复位
- 服务地址存储在本地；API Key 存入 macOS 钥匙串；图片和历史记录位于应用支持目录

## API 约定

应用会根据模型自动选择请求方式：Gemini 会识别服务端的 `/v1beta/models` 目录并使用 `generateContent`；GPT 使用 OpenAI 兼容的 `/v1/images/generations` 和 `/v1/images/edits` 接口。GPT 发送 `size`、`quality`、`background`，Gemini 发送比例与图像尺寸字段。

## 打包

在 macOS 上执行：

```bash
pnpm run build:mac
```

生成文件位于 `dist/`：

- `PardxImage-0.1.5-macos-universal.dmg`：通用安装镜像（Apple Silicon 与 Intel Mac，最低 macOS 13）
- `PardxImage-0.1.5-macos-universal.zip`：通用应用压缩包

打开 DMG 后，将 `PardxImage.app` 拖到 `Applications` 别名即可安装。当前构建为本地 ad-hoc 签名，未经过 Apple 公证；首次打开如遇到 Gatekeeper 提示，请在 Finder 中按住 Control 点击应用并选择“打开”。
