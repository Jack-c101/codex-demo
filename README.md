# codex-demo
practice codex project

---

# Codex CLI + DeepSeek V4 配置示例

Codex CLI(OpenAI 官方开源终端编程代理)接入 DeepSeek V4 的完整配置示例,
含自定义模型元数据目录,解决 "Model metadata not found" 警告并正确识别 1M 上下文。

## 文件说明

| 文件 | 作用 |
|------|------|
| `config.toml` | Codex 主配置:默认模型、provider、1M 上下文窗口、模型目录引用 |
| `model_catalog.json` | 自定义模型元数据:deepseek-v4-flash 的上下文/推理等级/工具能力声明 |

## 安装 Codex CLI(WSL2 / Linux)

```bash
# 方式一:Node.js 18+
npm install -g @openai/codex

# 方式二:免 Node 原生安装
curl -fsSL https://codex.cli.openai.com/install | bash
```

## 使用步骤

```bash
# 1. 把两个文件放到 ~/.codex/
cp config.toml model_catalog.json ~/.codex/
#    注意:config.toml 中 model_catalog_json 是绝对路径,
#    用户名不是 jack-c101 时请改成自己的路径

# 2. 设置 API Key(在 https://platform.deepseek.com 申请)
export DEEPSEEK_API_KEY="sk-你的key"   # 建议写入 ~/.bashrc

# 3. 在 git 仓库内启动(Codex 必须在 git 仓库中运行)
cd 你的项目 && codex
```

## 关键配置说明

- `wire_api = "responses"`:2026 年 2 月起 Codex 仅支持 Responses API,
  `deepseek-v4-flash` 是 DeepSeek 当前唯一原生支持 Responses API 的模型
  (`deepseek-v4-pro` 尚未支持,预计 2026 年 8 月初上线)。
- `model_catalog_json` 必须是 **顶层 key**,不能放在 `[model_providers.*]` 块内,
  否则会被静默忽略。
- 目录 JSON 的 `base_instructions` 与 `experimental_supported_tools` 为必填字段,
  缺失会导致解析失败。
- 不配置模型目录时的表现:功能正常,但警告 "Model metadata not found",
  且上下文窗口按兜底的 272K 计算,自动压缩会提前触发。

## 验证

```bash
codex debug models   # 应能看到 deepseek-v4-flash,context_window = 1000000
codex exec "hi"      # 端到端对话测试
```
