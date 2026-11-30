## 目标分支

- [ ] 常规变更（`feat` / `fix` / `docs` / `chore` 等）：目标分支为 `dev`
- [ ] 发布集成或紧急热修（`dev` / `hotfix/*` / `release/*`）：目标分支为 `main`

## 变更概述

<!-- 一句话概括本次 PR 做了什么 -->

## 变更动机

<!-- 说明解决的问题或目标；关联 Issue 请写 Closes #xxx / Fixes #xxx -->

## 受影响平台

- [ ] 桌面端（Windows/macOS/Linux）
- [ ] Android
- [ ] iOS
- [ ] HarmonyOS NEXT
- [ ] 文档 / CI 流水线 / 项目基础设施

## 验证方案与结果

- [ ] 桌面端：通过本地构建与测试，并按 `docs/testing.md` 完成必要验收
- [ ] Android：通过 `cd apps/android && ./gradlew test`
- [ ] 文档变更已同步更新中文文档与 `docs/en/` 英文镜像

## 提交前检查清单

- [ ] PR 标题符合 Conventional Commits 规范（如 `feat(desktop): ...`）
- [ ] 未提交构建产物、本地环境目录、IDE 配置或 `.DS_Store`
- [ ] 未提交任何敏感凭证（Cookie、账号密码、验证码、keystore、`.env`）
- [ ] 单文件体积不超过 5 MB
- [ ] 功能 PR 未修改版本号
