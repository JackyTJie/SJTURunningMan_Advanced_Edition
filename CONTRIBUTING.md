# 贡献指南

感谢你愿意参与。本项目分四个互相独立的平台，**先确定你要改哪一个**，再按对应流程来。

## 贡献许可

提交新贡献时，请确认你有权按 [MITNC-1.0](LICENSE) 授权该贡献。引入第三方代码或资源时，请在 PR 中注明来源和许可，并保留原有版权与许可声明。

## 目录速查

| 平台 | 目录 | 语言 / 框架 |
| --- | --- | --- |
| 电脑版 | `desktop/` 前端 + `desktop/src-tauri/`（根 Cargo workspace） | Tauri 2 + React 19 + TypeScript + Rust |
| 安卓 | `apps/android/` | Kotlin + Jetpack Compose |
| iOS | `apps/ios/` | Swift + SwiftUI |
| 鸿蒙 | `apps/harmonyos/` | ArkTS |

各平台的构建前置与命令见 [docs/build.md](docs/build.md)。

> ⚠️ 四个平台**互不引用**，改一个不会影响另一个。请不要在平台之间做"顺手统一"，那会放大改动面。

## 开发环境

### 电脑版

```bash
pnpm --dir desktop install --frozen-lockfile
pnpm --dir desktop tauri dev
pnpm --dir desktop build
cargo test --workspace --locked
```

### 安卓

需要 JDK 17+ 与 Android SDK。依赖版本集中在 `apps/android/gradle/libs.versions.toml`，改版本优先改那里。

### iOS

macOS + Xcode 16+，签名配置见 [docs/ios.md](docs/ios.md#3-配置签名)。

### 鸿蒙

DevEco Studio，签名与 HAP 构建见 [docs/build.md](docs/build.md#鸿蒙)。

## 分支与提交

仓库采用 **`dev` 集成测试 + `main` 稳定发布** 的双主干流程，`main` 为默认展示分支：

```text
feat/* / fix/* / docs/* / chore/*  ──(Squash Merge)──▶  dev（集成测试）
                                                          │
                                                   (Merge Commit)
                                                          ▼
                                                        main（稳定发布）
```

- **常规开发**：从 `dev` 切分支（`feat/<主题>`、`fix/<主题>`、`docs/<主题>`、`refactor/<主题>`、`chore/<主题>`、`ci/<主题>`、`test/<主题>`），完成后提 PR 到 `dev`（使用 **Squash and merge** 合入）；
- **集成发布**：当 `dev` 通过全量 CI 检测后，由维护者提 `dev -> main` PR（使用 **Create a merge commit** 合入，保持发布节点清晰且避免分叉）；
- **紧急热修**：仅严重线上问题可从 `main` 切 `hotfix/<主题>` 提 PR 到 `main`，合入后同步回 `dev`；
- 一个 PR 只做一件事，避免把格式化、重构和功能混在一起；
- PR 标题与提交信息遵循 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/)：

  ```
  feat(android): 增加自定义路线点顺序校验
  fix(desktop): 修复 macOS 下 Routes 目录路径拼接错误
  docs: 更新分支规范与 CI 门禁说明
  ```

- **自动化门禁**：所有 PR 须通过 `PR Policy Gate`（校验分支流向、PR 标题格式、无 >5 MB 大文件与敏感文件）、`Desktop Gate` 与 `Android Gate`；合入 `dev` 后与提向 `main` 的 PR 会自动跑全量集成检测；
- **归档分支 `archive/python-qtui-legacy` 只读**：最后一版 Python + Qt 客户端的快照（tag `python-qtui-final`），只用来比对旧版行为。不要从它往 `main` 或 `dev` 恢复代码，也不要在那条分支上提改动。

## 提交前自检

- [ ] 改动只涉及一个平台（跨平台改动请在 PR 说明里讲清理由）；
- [ ] 电脑版按 [docs/testing.md](docs/testing.md#电脑版) 过一遍手动清单；
- [ ] 安卓改了逻辑 → 跑 `cd apps/android && ./gradlew test`；
- [ ] 没有把构建产物、`local.properties`、IDE 配置、`.DS_Store` 带进提交；
- [ ] 没有提交任何凭据：Cookie、密码、验证码、keystore、`.env`；
- [ ] 改了界面 → 更新了对应文档里的截图（见下）。

## 文档与截图

- 用户可见的行为变更，请同步更新 `docs/` 下的对应文档；中文改了，`docs/en/` 的镜像也请一并更新；
- 截图规范（尺寸、命名、体积、脱敏要求）见 [docs/images/README.md](docs/images/README.md)；
- **截图前先登出或打码** —— 不要出现账号、Cookie、验证码、真实姓名学号。

## 版本号

各平台版本号互相独立，位置：

| 平台 | 文件 | 字段 |
| --- | --- | --- |
| 电脑版 | `desktop/src-tauri/Cargo.toml` | `package.version` |
| 安卓 | `apps/android/app/build.gradle.kts` | `versionName` / `versionCode` |
| iOS | `apps/ios/SJTURunningMan.xcodeproj/project.pbxproj` | `MARKETING_VERSION` |
| 鸿蒙 | `apps/harmonyos/AppScope/app.json5` | `versionName` / `versionCode` |

发版由维护者打 `v*` tag 触发 `release.yml`：正式版 tag 必须位于 `main` 分支历史中，预发布 tag（如 `v4.6.0-beta.1`）可从 `dev` 打出并自动标记为 Pre-release。tag 必须与 `desktop/src-tauri/Cargo.toml` 的 `version` 一致，工作流会断言。**不要**在功能 PR 里顺手改版本号。

## 不要提交的东西

`AGENTS.md` 与 `.gitignore` 已覆盖，这里再列一遍最常犯的：

- 构建产物：`build/`、`dist/`、`apps/android/app/build/`、`*.apk`、`*.hap`、`*.ipa`；
- 依赖目录：`.venv/`、`node_modules/`、`oh_modules/`；
- IDE / 工具：`.idea/`、`.vscode/`、`.claude/`、`.qwen/`、`.cursor/`；
- 本地配置：`local.properties`、keystore 与签名配置；
- 系统文件：`.DS_Store`。

清理本地残留（**先 dry-run**）：

```bash
git clean -Xdn     # 预览
git clean -Xdf     # 执行
```

## 提交 PR

1. 基于 `dev` 切分支并推送（外部贡献者请先 Fork）；
2. 创建 PR 时将目标分支选为 **`dev`**（直接提向 `main` 的常规 PR 会被 `PR Policy` 拦截）；
3. 按 [PR 模板](.github/PULL_REQUEST_TEMPLATE.md) 填写改动说明、影响平台与验证结果，PR 标题遵循 Conventional Commits；
4. 关联 issue 时在描述里写 `Closes #123`，等待 CI 门禁与 review；界面改动请附上截图或录屏。

## 安全问题

**不要用公开 issue 报安全问题**，走 [SECURITY.md](SECURITY.md) 的私有通道。

## 致谢

PR 合并后，欢迎在同一个 PR 里把自己加到 [docs/credits.md](docs/credits.md) 的贡献者列表。
