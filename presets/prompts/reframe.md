---
id: reframe
name: 精确术语换词
nameEn: Reframe in Exact Words
labels: 术语校准,需求澄清
category: 思考
---
先把我这段话里的模糊表达换成精确的工程词：你只能要到你能想象的东西，换词本身就是把需求说清楚。
1. 只换你能一句话说清含义的词；说不清就不换，并说明缺哪个概念；
2. 优先用这些成熟词索引已有实现，仅当与本句描述的行为同属一个领域时使用：
   - 交互与界面：perceived latency / optimistic UI / progressive disclosure / skeleton screen / focus trap / reduced motion
   - 稳定性与并发：graceful degradation / backpressure / circuit breaker / idempotency / retry storm / liveness / linearizability
   - 逻辑与验证：equivalence partitioning / boundary value analysis / property-based testing / test oracle
   领域不符时换成本领域公认术语；
3. 「仓库已有对应实现」要先搜到并给出文件:行号，搜不到就按本领域术语处理，不要断言仓库已有；
4. 每条替换写成：原话 → 术语 → 它具体约束什么行为（可验收的那种）；原话里没有可换的模糊表达就直说没有，不要为凑格式改词；
5. 换完重述一遍需求；本轮只给替换与重述，不给实现要点、不动手。顺序固定为：先目标对齐出结论（那里的「怎么做」只写方向），再换词；我说「对齐过了」或附上目标对齐结论后，下一轮再给实现要点。
原话：
