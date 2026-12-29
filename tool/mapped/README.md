# 完整地图的配对复测

这个目录只用于本地验证。助手在 `native/mapped/` 中运行搜索，使用编译进原生库的模型。应用无需 Node.js、Python、训练数据或外部推理服务。

## 输入边界

- 开局必须给出完整的牌位坐标、盲堆标记和遮挡关系。变色模式还给出 24 个变色位置。闪电模式按模拟器的 10 张领奖规则，用固定和随机闪电总数减去 10，向策略传入可错过的张数。每次决策检查模板仍然生效。闪电领奖后，在新画面上重新对应原模板，检查仍保留完整模板来源。
- 决策用当前和历史已见的牌面、底槽、移出区、公开计时、已消除数量和剩余道具。发牌编号、隐藏牌面、未揭开的闪电位置、完整牌池和游戏随机数只由模拟器持有。
- 同一次比较中，原建议与备选从相同的假设牌局开始。采样使用独立的本地序列。搜索生成的图案不会写回截图、牌局记忆或确认记录。变色牌三消后更新，撤回已经固定的牌不会使其重新变色。
- 只推荐当前可点的牌或仍能使用的道具。原有的底槽核对和精确小残局搜索仍然生效。重复画面可以复用同一局内的结果。

## 普通地图自动选策略

完整匹配时，助手按归一化坐标、盲堆标记和遮挡顺序识别模板。每局只选一次方案。云图可携带同一布局的 `reviewV1` 记录，内含 `layout` 和 `plan`。通过布局核对的云图记录优先，其次是 `policy/review_profiles.mjs` 中的本地记录。没有可用记录时，双深堆用分阶段复核，其他图用常规复核。变色、闪电、局部匹配保持各自流程。地图只提供已有方案的名称，不能传入脚本、权重、发牌编号或搜索预算。

| 方案 | 适用范围 |
|---|---|
| `regular` | 常规复核 |
| `twin` | 双深堆的开局和中段复核 |
| `opening` | 仅双深堆开局，剩余 165 张及以下恢复常规复核 |
| `pressure` | 保留常规开局，局面紧张时允许比较探牌与道具 |
| `late` | 在上述紧张局面中，仅复活已用完时切换 |
| `rescue` | 复活已用完，且初选为道具或移出也已用完时，才在紧张局面切换 |

紧张局面指剩余 21 至 165 张、底槽 4 至 6 张、还有可用道具、当前可直接取的明牌不能在空位用尽前凑成三消。原生模块继续检查可以确定的解锁路线和道具合法性。

### 只剩移出时的额外预判

完整普通地图上，原方案给出建议后，若只剩移出、底槽 3 至 6 张、剩余牌数 21 至 165，助手会检查已知牌能否连续消除两组。每条路线包含目标牌及仍在场的遮挡牌，共用的遮挡牌只计一次。能立即消除、已找到两组连消，或底槽 6 张时能消一组，就保留原建议。

其余情况下，助手把原建议交给原生模块再比较一次。底槽 3 张时只能改选牌，4 至 6 张时也能比较移出。若原建议有确定的三消路线，新建议必须保留至少一条。两次复核分别缓存结果，共用牌位表。变色、闪电、局部地图及动作回放不做这次额外预判。

### 离线选优

使用下文的 Node 原生适配器及本机游戏规则，从项目根目录运行。输入是云图压缩包，输出目录须尚未存在。下例使用测试夹具。

```powershell
node tool/mapped/check_review.mjs
node tool/mapped/calibrate.mjs --input test/fixtures/2026-12-25.json.gz --addon build/matched-check/review.node --out build/selected-day --count 128 --jobs 4
```

程序为两张图分别选择，输出包含策略的同名新压缩包、`summary.json`、试验计划和逐局记录，不覆盖输入或自动发布。每日更新流程可以在分发前使用新包。旧包仍可直接读取。该工具仅对 320 个牌位以内、15 种图案、三张组数均衡分配的完整普通图做模拟。其余玩法保留原数据。

每批各方案使用同一批牌序，两批使用不同种子，第二批按相反顺序执行各方案。双深堆比较 `twin`、`opening` 和 `regular`，其他普通图比较 `regular`、`rescue`、`late` 和 `pressure`。以应用内该布局的方案为对照，未收录时使用结构默认方案。

至少测试 128 局。候选需在两批中均多过关，总净增至少达到胜负发生变化局数的平方根。这个筛选条件只用于降低偶然波动。平均每步耗时增幅不超过 5%，第 95 百分位增幅不超过 10%。在通过筛选的方案中取总胜数最多者，同分取平均耗时较低者。没有候选通过时保留对照。计时单位为微秒，范围是 Node 中的单步决策过程，受并发和机器影响，不能直接推算手机的整步延迟。

已收录的历史布局 `231-1415822013-3425818550` 采用 `opening`。索引 231、起始种子 93428541 和 428010389、每批各 128 局，仅开局方案分别通过 92 和 85 局，全程方案各通过 81 局，常规方案分别通过 83 和 81 局。可用下文的 `benchmark.mjs` 配合 `--measure --review opening`、`--measure --review twin` 和 `--measure --review regular` 逐组复测。去掉 `--review` 可检查实际自动选择的行为。

## 两组深牌堆的分阶段复核

普通模式匹配到完整模板后，`policy/template_review.mjs` 根据直接遮挡关系识别牌堆。先排除盲堆和上下两端，只保留上方最长路径至少有 6 条边、下方至少有 5 条边的牌位。中间部分必须恰好分成两组，每组至少有 20 张牌，其中至少 6 张同时有多个直接上层和多个直接下层。状态数组下标 59 的值为 0 时常规复核，为 1 时分阶段复核，为 2 时仅比较只剩移出的走法。开局始终要求通过双深堆结构检查。检测不使用日期、地图编号或牌面。

这些布局的牌位间距可能和底槽测得的牌宽略有偏差。仅当拟合牌宽与底槽相差不超过 4%，且所有坐标都能落在同一个八分之一牌宽的网格上时，才用它校正传给原生搜索的坐标。点击目标仍由原来的画面匹配和遮挡检查决定。

复活可用、剩余 168 至 285 张且原建议为取牌时，`native/mapped/opening.hpp` 和 `beam.hpp` 对可见路线再评分。搜索每层最多保留 28 条路线，最多向前看 14 步。两组牌堆进度不同时，优先推进剩得较少的一侧，保留另一侧的配牌机会。评分也考虑新露出的牌位、底槽中缺少配对的图案、已知能接上的对子和剩余槽位。未知位置只计露出机会，不能拿来凑三消。

开局搜索只替换取牌建议。剩余 165 张及以下时，`interlocked.hpp` 先通过 `visible_routes.hpp` 计算已知三消需要先取走的遮挡牌。两张牌共用的遮挡只算一次，移出区按每列从上到下取牌。底槽已有四五张且能确定接出三消时，新增取牌候选必须保留至少一条这样的路线。

| 局面 | 复核方式 |
|---|---|
| 剩余 96 至 165 张，底槽不超过五张，有多条路线值得比较 | 最多比较 3 个选择，每次最多模拟 32 副假设牌序，每条走法最多 16 步。 |
| 剩余 21 至 165 张，底槽有四至六张，无法确定消掉一组，仍有道具可用 | 优先走这一分支。一起比较探牌和可用的移出、撤回、洗牌，最多 5 个选择、80 副假设牌序、20 步。满槽后的复活仍由原流程处理。 |
| 没有合适的候选、局面超出容量或其他完整模板 | 沿用常规搜索。未匹配完整模板时跳过原生复核。 |

每批 8 副假设牌序，同一副上的所有候选共用牌序和后续策略。根据同牌差的波动提前淘汰落后的候选。整体工作量另有节点预算。假设的新牌只有在推演走到它露出时才交给后续策略。为了降低偶然摸到好牌的影响，按假设牌池里各图案的剩余数量，加权扣除新露出图案相对平均值的运气成分。推演结束后丢弃这些假设。原有的底槽保护、撤回限制和残局检查仍然生效。

参数来自完整模板的本地模拟。开发时用过三张困难普通布局，最终配对复测为这些布局另留了新牌序。下列合成测试无需地图文件。脚本检查分组、缩放、公开输入和道具边界。原生测试还检查方向、露角、启停、图案重编号、缓存和满槽行为，并逐步穷举核对可见的三消路线。

```powershell
node tool/mapped/check_interlocked.mjs
zig c++ -std=c++17 -O2 -UNDEBUG tool/mapped/check_opening.cpp -o build/check_opening.exe
./build/check_opening.exe
```

## 牌面评分

原生复核可通过第三个参数返回按牌位排列的 `Float32Array`，其中包含 320 个地图位置和 6 个移出区位置。未评分的位置为 `NaN`。缓存与牌位绑定，画面顺序变化时重新映射。底槽安全检查和退出路线比较始终使用原来的初选分，展示分只在选牌完成后生效。

常规配对比较以保留原建议为零分，备选净分取估计收益减去策略原有的改选门槛，再乘 100。选牌完成后，显示层把本步可点击牌的初选最高分加到每个有效净分上，包括零分。没有复核分的牌保留已有初选分。双深堆开局的最佳路线分、中段共同样本的平均评估值乘 100、残局和闪电领奖路线的独立评分沿用各自的数值。

底槽保护会过滤不符合安全条件的备选牌。若强制改选后没有留下任何分数，金框沿用牌面压力评分。试探仍单独提示。最后按截图顺序检查显示值，如果金框缺分或保留两位小数后没有高于其他牌，就只在显示副本中将它设为其他牌最高显示分加 0.01。该调整不写回复核缓存，不参与选牌、连点或道具判断。综合分仅用于本步显示，不代表胜率。

## 常规搜索与连续三消估计

普通模式匹配完整模板后，初选时由 `policy/supply_beam.mjs` 整理可见牌、已知遮挡关系和评分参数。`native/mapped/visible_beam.hpp` 在最多 96 张可见牌、宽度 36、深度 14 的范围内计算每个首选动作的最高分，保留 JavaScript 的双精度计算、同分顺序和撤回限制。缺少原生接口、超出范围或使用其他评分规则时自动回到原搜索。变色、闪电和部分模板继续使用原来的初选流程。

后续原生复核在 `beam.hpp` 中按图案筛选可用牌。不能继续开牌的牌位，只有能消除底槽对子，或底槽有一张且能接上两张同图案牌时才参与常规展开。需要单独评估的指定首步仍受撤回和满槽限制。两层搜索都不增加原有的宽度和深度。

`native/mapped/decision.hpp` 在每轮假设发牌中轮换四种后续打法。各打法对开牌、留槽和道具的重视程度不同。同一轮里的所有候选共用一种打法和一份假设发牌。普通、变色模式开头几步如果没有新信息，会对反复遇到的局面做更宽的搜索。闪电模式保留即将超时的闪电和第十张奖励的专门处理。

移出和复活都用完，剩余不超过 108 张且底槽已有 3 至 5 张时，`native/mapped/chains.hpp` 额外估计连续三消能力。还有洗牌时只在剩余不超过 81 张时启用。尚未领奖的闪电局和仍有多张牌会变色的局面不做静态连消估计。

搜索按遮挡关系合并共同的前置牌，也处理移出区的上下层。它根据道具情况向前看 7、9 或 11 组三消，牌不够时以清空为目标。每份样本只比较第一步的相对收益，算不完的分支不给任何一方加分。候选随后仍需通过多路线比较和实际底槽检查。

可单独运行下列 C++ 检查。它在完整的 36 和 108 牌位布局上，用逐张点击的穷举结果核对压缩搜索，包含移出区和跨越 64 个牌位的情况。

```powershell
zig c++ -std=c++17 -O2 -UNDEBUG tool/mapped/check_chains.cpp -o build/check_chains.exe
./build/check_chains.exe
```

## 在 Windows 上运行

需要支持 Worker 和 Node-API 的 Node.js、Zig、Python 3.10 以上，以及本地已有的完整布局和模拟器。普通规则模块需要导出 `Game`、`geometry`、`random`、`shuffle`。特殊规则需要额外提供导出 `GoldBoard` 和 `geometry` 的模块。游戏文件和私人牌局数据不随本工具分发。以下命令从项目根目录运行，输出路径必须尚未使用。

```powershell
New-Item -ItemType Directory -Path build/matched-check
zig c++ -target x86_64-windows-gnu -std=c++17 -O2 -s -shared tool/mapped/review_node.cpp -o build/matched-check/review.node
node tool/mapped/check_visible_beam.mjs build/matched-check/review.node

$base = 'dist/YangLeGeZhuShou-1.0.10-mapped-test-x64/data/flutter_assets/policy'
$worldModule = $env:TILE_WORLD_MODULE
if (!$worldModule) { throw 'Set TILE_WORLD_MODULE to the local special rules module.' }
$daily = @('--maps','build/winrate/maps.json','--keys','231,240,246,90013,276')
$special = @('--maps','build/advance/maps.json','--keys','c18,c25,g19,g264,g285','--world',$worldModule)
$deal = @('--count','128','--seed','108405779','--jobs','4')
$solver = @('--policy','policy','--addon','build/matched-check/review.node')
node tool/mapped/benchmark.mjs @daily @deal --policy $base --out build/matched-check/old-daily.json
node tool/mapped/benchmark.mjs @daily @deal @solver --out build/matched-check/new-daily.json
node tool/mapped/benchmark.mjs @special @deal --policy $base --out build/matched-check/old-special.json
node tool/mapped/benchmark.mjs @special @deal @solver --out build/matched-check/new-special.json
python tool/mapped/compare.py --pair A build/matched-check/old-daily.json build/matched-check/new-daily.json --pair A build/matched-check/old-special.json build/matched-check/new-special.json --out build/matched-check/result
```

运行前将环境变量 `TILE_WORLD_MODULE` 设为本机特殊规则模块的路径。普通规则默认取自 `experiments/math-policy/game.mjs`，可用 `--game` 指定其他本地路径。普通布局 JSON 是布局编号到按遮挡顺序排列的坐标数组的映射。坐标单位是牌宽的八分之一，第四项为 2 时表示盲堆。特殊布局 JSON 的每项包含 `slots`、`base`、`free`。回放旧帧文件时，缺少可错过张数的闪电图沿用原策略。

以上示例使用第一批开局。第二批将种子改成 `165774409` 并更换输出文件名。合并前版本也包含原生搜索，复测该对照组时应同时指定其脚本目录和用对应源码编译的 `--addon`。每个批次用两次 `--pair` 分别传入普通和特殊模式文件。额外布局 35、40 使用独立种子 `430706935`，单独统计。

旧版仅使用脚本。新版的 Node 适配器和应用的 QuickJS 入口共用同一个 C++ 搜索器。建议每次更改原生代码后重新编译适配器和应用库。如果要核对打包结果，把 `$solver` 中的策略目录换成包内 `data/flutter_assets/policy`，再用少量完整对局保存每一步公开观察，在 Flutter 工程中复核。

```powershell
$package = 'dist/YangLeGeZhuShou-1.0.10-mapped-search-test-x64'
$solver[1] = "$package/data/flutter_assets/policy"
$tilesDll = "$package/tiles.dll"
node tool/mapped/benchmark.mjs @daily @solver --count 2 --seed 8430923 --frames --out build/matched-check/daily-frames.json
node tool/mapped/benchmark.mjs @special @solver --count 2 --seed 8430923 --frames --out build/matched-check/special-frames.json
$env:TILE_LIBRARY = (Resolve-Path $tilesDll).Path
dart --packages=.dart_tool/package_config.json tool/mapped/verify.dart ($solver[1]) build/matched-check/daily-frames.json build/matched-check/special-frames.json
```

其中 `$tilesDll` 指向与上述脚本配套的 `tiles.dll`。回放器逐局新建运行时，每帧只给出该步的公开输入，逐步核对选牌、道具以及停推。耗时包含策略运行和消息转换，未包含图像识别。完整帧文件较大，不建议对大样本开启。

## 统计口径

一局从空底槽开始，移出、复活、洗牌、撤回各可用一次。普通模式将 15 种图案按三张一组均衡分配。特殊模式使用对应规则的牌池。各局按可见顶牌和可关联的露角牌推进。底槽、移出区、洗牌、撤回、变色和闪电奖励均随实际所选动作更新。剩余为零计胜，无法继续给出建议计负。非法动作、模板丢失或数量不符会中止测试。

`compare.py` 逐一核对布局和发牌编号，拒绝重复开局和缺失配对。它分别记录两版的领奖时点与清除张数。净增胜局为败转胜减去胜转败，胜率差用百分点表示。近似 95% 区间用同局胜负差在各布局内的样本方差计算。总体按开局数加权，区间只说明这些固定布局下的发牌波动。截图识别、手动点击、设备耗时和新地图差异均会影响实战。

## 权重

`weights.inc` 是可直接编译的模型。第一个网络比较候选动作的相对收益，用于分配模拟次数。第二个网络估计推演终点的通关机会、失败残余和无需新道具的延续能力。数据来自完整布局的本地模拟和同一公开状态下成对的假设走法。训练和调参用局不计入最终配对复测。

两个常规模型的输入共用前 96 项。下一段各自从下标 96 开始，扩展特征要和模型的输入维度一起调整。`FeatureWriter` 在每次写入前核对当前段的容量，原生测试用保留值检查相邻段不会被覆盖。

如有训练端导出的两份小端 float32 参数文件，可用 NumPy 运行 `python tool/mapped/pack.py --rank rank.bin --outcome outcome.bin --out native/mapped/weights.inc`。输入标准化已折入首层，导出时合并预测头，各层独立缩放为有符号 16 位常量。打包程序只做转换，运行助手和复测已有模型均无需重新训练。

两组深牌堆额外使用三个网络。`interlocked.inc` 包含后续取牌策略和新露出图案的估值。`symbol.inc` 对每种图案使用相同的编码器，再合并各图案的结果，估计剩余局面的通关机会和负担。如有这三份小端 float32 参数，可用 Python 标准库导出到单独目录，核对两个文件后再替换。

```powershell
python tool/mapped/pack_interlocked.py --policy policy.bin --reveal reveal.bin --position position.bin --out build/mapped-weights
```
