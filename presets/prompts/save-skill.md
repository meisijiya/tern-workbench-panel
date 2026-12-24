---
id: save-skill
name: 流程存成技能
nameEn: Save Skill
labels: 技能沉淀,流程复用
category: 执行
source: https://github.com/Chee-0806/potato-skills/blob/main/skills/potato-save-skill/SKILL.md
---
把刚才已经验证通过的流程写成一份可复用的技能文档。只继承本次对话中已确认的步骤和例外，移除私密数据和临时路径；流程尚未验证通过时先说明还差什么，不要急着写。
输出一份 SKILL.md，包含 YAML 头（name 与 description）和以下五项正文：
1. 什么时候用：触发场景；
2. 需要什么输入：开始前需要我提供什么；
3. 具体怎么做：按顺序的步骤；
4. 交付附什么证据：截图、链接、前后对比、测试结果等；
5. 哪些情况必须先问我：需要停下来的边界。
把过程中踩过的坑写进步骤里的注意事项，并附一条应触发的请求和一条不应触发的请求。写完后先给我看，确认后再保存；目标文件已存在时先展示差异，授权范围外不覆盖。
