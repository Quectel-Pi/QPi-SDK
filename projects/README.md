# 用户应用源码

`newapp 名称 模板` 默认在本目录创建工程；工程名沿用入口限制（字母、数字、下划线）。
内置 hello_demo 是已有示例；用户也可以直接编译 SDK 外的工程，无需复制到这里。

- 源文件、头文件、CMakeLists、Makefile、项目配置放在工程目录中，按需提交 Git。
- Debian CMake 缓存和产物由 buildapp 放到 build/debian/apps/工程名-路径摘要。
- Makefile 工程遵守自己的输出规则；新增工程应优先支持独立输出目录，不擅自给第三方工程强加 OUT_DIR。
- M2-Linux 构建使用 buildm2linuxapp，不复用 Debian 缓存。
- 应用示例从 [模板](../docs/templates/README.md) 生成后放在本目录。

详见 [目录规范](../docs/directory-layout.md) 和 [应用开发技能](../skills/10-build-deploy/app-build/SKILL.md)。