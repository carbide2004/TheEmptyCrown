# 《空冕 / The Empty Crown》音效 ElevenLabs Sound Effects 生成清单

本清单对应 `scripts/view/battle_audio_view.gd` 与 `scripts/view/ui_audio.gd` 中的全部 **55 个写实音效槽位**（32 条基础战场音效 + 11 条扩展战场音效 + 12 条大地图/城邦/界面交互音效），专为 [ElevenLabs Sound Effects](https://elevenlabs.io/app/sound-effects) 编写，由 `tools/fetch_elevenlabs_audio.py`（使用 `ELEVENLABS_API_KEY_2`）自动批量拉取。

> **BGM 生成提示词指南**：背景音乐（城镇酒馆、战时大地图、小规模遭遇战、王廷外交、六国大地图区域主题曲等 14 首扩展曲目）的即放即用 AI 生成提示词，详见同目录下的 [`BGM_PROMPTS.md`](./BGM_PROMPTS.md)。

## 替换说明（零代码生效）
1. 在 ElevenLabs 生成并下载音频（直接用默认 **`.mp3`** 或 `.wav` / `.ogg` 均可，无需转码）。
2. 按下表中的 **基础文件名** 命名，直接放进 `assets/audio/` 目录（例如 `melee_steel_01.mp3`）。
3. `BattleAudioView` 加载优先级为：**`.ogg` > `.mp3` > `.wav`**；放进 `.mp3` 后会自动覆盖同名的基础 `.wav`，重启游戏即生效。
4. **ElevenLabs 参数建议**：
   - `Prompt Influence` 建议设在 **`0.35 ~ 0.50`**（太低容易跑偏，太高容易发干）；
   - 标注 **循环 = 开** 的 4 条请打开 ElevenLabs 的 **Loop** 开关，其余全部关闭；
   - 生成时优先挑**开头紧贴 0 秒、无多余前奏静音、无背景音乐**的候选。

---

## 一、环境底噪与动作循环（4 条，需开启 Loop）

### 1. `amb_wind_field` — 温带草原 / 山地 / 荒原微风底噪
- **建议时长**：`8s ~ 12s` | **循环**：开 (`Loop: ON`)
- **Prompt**：
  > Subtle outdoor medieval open grassland wind blowing gently across rolling hills, soft airy breeze, sparse distant meadow atmosphere, no birds, no music, no voices, seamless natural field ambience

### 2. `amb_wind_snow` — 霜原雪地寒风底噪
- **建议时长**：`8s ~ 12s` | **循环**：开 (`Loop: ON`)
- **Prompt**：
  > Cold winter mountain wind howling softly across a snowy tundra battlefield, hollow icy gusts, crisp desolate northern atmosphere, no voices, no music, seamless outdoor winter ambience

### 3. `amb_wind_desert` — 日轮沙漠干热风沙底噪
- **建议时长**：`8s ~ 12s` | **循环**：开 (`Loop: ON`)
- **Prompt**：
  > Dry warm desert wind blowing across open sand dunes with subtle fine sand hiss, arid sunlit canyon breeze, sparse atmosphere, no voices, no music, seamless desert ambience

### 4. `loop_hooves` — 骑兵群高速驰骋马蹄循环
- **建议时长**：`6s ~ 10s` | **循环**：开 (`Loop: ON`)
- **Prompt**：
  > Group of armored medieval warhorses galloping together across packed dirt and grass, rhythmic muffled thunderous hoofbeats, subtle leather saddle creak, no neighing, no shouting, no music, seamless loop

---

## 二、3D 战斗瞬态音效（10 条，关闭 Loop）

### 5. `melee_steel_01` — 刀剑钢刃碰撞（变体 1：脆亮拼剑）
- **建议时长**：`0.5s ~ 0.8s` | **循环**：关
- **Prompt**：
  > Single sharp realistic medieval steel sword clash, crisp iron blade ringing against blade, short metallic scrape, outdoor foley, no voices, no music

### 6. `melee_steel_02` — 刀剑钢刃碰撞（变体 2：沉重劈砍）
- **建议时长**：`0.5s ~ 0.8s` | **循环**：关
- **Prompt**：
  > Single heavy medieval battle axe or broadsword striking iron armor plate, gritty metallic impact clang with short gritty ring, realistic outdoor combat foley, no voices, no music

### 7. `melee_shield_01` — 重盾格挡（变体 1：木盾闷击）
- **建议时长**：`0.5s ~ 0.7s` | **循环**：关
- **Prompt**：
  > Single heavy sword blow blocked by a thick oak medieval kite shield, punchy wooden thud with faint iron rim rattle, realistic close combat foley, no voices, no music

### 8. `melee_shield_02` — 重盾格挡（变体 2：圆盾铁钉撞击）
- **建议时长**：`0.5s ~ 0.7s` | **循环**：关
- **Prompt**：
  > Single weapon impact hitting a sturdy Viking round wooden shield with iron boss, solid dull wood knock and subtle metal clink, outdoor battle foley, no voices, no music

### 9. `ranged_bow_01` — 弓箭发射（变体 1：长弓拉放）
- **建议时长**：`0.5s ~ 0.7s` | **循环**：关
- **Prompt**：
  > Single realistic medieval longbow shooting an arrow, taut bowstring twang followed immediately by crisp feathered arrow air whoosh, outdoor foley, no impact, no music

### 10. `ranged_bow_02` — 弓箭发射（变体 2：反曲复合弓）
- **建议时长**：`0.5s ~ 0.7s` | **循环**：关
- **Prompt**：
  > Single snappy medieval recurve horse bow release, tight string snap and fast sharp arrow zip through the air, clean dry outdoor foley, no impact, no music

### 11. `ranged_crossbow` — 重弩击发
- **建议时长**：`0.5s ~ 0.7s` | **循环**：关
- **Prompt**：
  > Single heavy medieval steel crossbow firing a bolt, crisp mechanical trigger latch click, powerful stiff bowstring thwack and fast heavy bolt zip, realistic outdoor foley, no music

### 12. `ranged_throw` — 投斧 / 标枪掷出破风
- **建议时长**：`0.5s ~ 0.8s` | **循环**：关
- **Prompt**：
  > Single heavy throwing axe or war javelin hurled hard through the air, forceful spinning whoosh swoosh with weight, outdoor medieval weapon foley, no voices, no music

### 13. `charge_impact` — 重骑兵冲锋撞阵
- **建议时长**：`0.8s ~ 1.2s` | **循环**：关
- **Prompt**：
  > Heavy armored medieval cavalry slamming into an infantry shield wall, thunderous bass impact crash, splintering wood shields and crunching plate armor, dramatic realistic war foley, no music

### 14. `ladder_raise` — 攻城云梯重重搭上石墙
- **建议时长**：`0.8s ~ 1.2s` | **循环**：关
- **Prompt**：
  > Heavy wooden medieval siege ladder slamming firmly against a stone castle battlement wall, solid heavy timber thud with rough stone scrape, realistic outdoor foley, no voices, no music

---

## 三、2D 指挥反馈与战局号角 / 战鼓（8 条，关闭 Loop）

### 15. `cmd_move` — 右键行军下令反馈
- **建议时长**：`0.5s ~ 0.7s` | **循环**：关
- **Prompt**：
  > Single subtle crisp medieval leather war drum tap, short clean tactical RTS move command cue, dry warm tone, not loud, no music

### 16. `cmd_attack` — 右键进攻 / 冲锋下令反馈
- **建议时长**：`0.6s ~ 1.0s` | **循环**：关
- **Prompt**：
  > Firm double strike on a deep medieval war drum accompanied by a brief crisp steel sword draw shimmer, punchy tactical attack order cue, no voices, no music

### 17. `cmd_formation` — F1~F4 变阵反馈
- **建议时长**：`0.5s ~ 0.8s` | **循环**：关
- **Prompt**：
  > Two tight synchronized medieval wooden shield knocks and armored boots locking into formation, crisp disciplined RTS formation change cue, no voices, no music

### 18. `horn_start` — 开战号角
- **建议时长**：`2.0s ~ 3.0s` | **循环**：关
- **Prompt**：
  > Single deep weathered medieval brass war horn blast echoing slightly across an open battlefield, gritty historical Total War battle start signal, low resonant animal horn or bronze carnyx, no music

### 19. `horn_rally` — 溃逃部队重整号角
- **建议时长**：`1.5s ~ 2.2s` | **循环**：关
- **Prompt**：
  > Inspiring rising two-note medieval bronze war horn call to rally troops back into formation, clear noble brass tone outdoors with subtle natural echo, no background music

### 20. `rout_drum` — 部队溃逃警示沉鼓
- **建议时长**：`1.0s ~ 1.5s` | **循环**：关
- **Prompt**：
  > Three tense descending muffled low war drum beats signaling soldiers breaking ranks and routing, ominous muted medieval skin drum roll, no voices, no music

### 21. `battle_victory` — 战役胜利定音
- **建议时长**：`2.5s ~ 3.5s` | **循环**：关
- **Prompt**：
  > Dignified medieval victory fanfare with two resonant brass war horns playing a noble fifth chord over deep kettledrum strikes, gritty historical war atmosphere, clean ending

### 22. `battle_defeat` — 战役战败定音
- **建议时长**：`2.5s ~ 3.5s` | **循环**：关
- **Prompt**：
  > Somber low medieval war horn playing a slow mournful descending note over a single heavy muffled bass drum hit, tragic historical battlefield defeat cue, clean decay

---

## 四、战吼、指挥人声与混战喧嚣（10 条）

### 23. `loop_melee_crowd` — 肉搏混战人群喧嚣循环
- **建议时长**：`8s` | **循环**：开 (`Loop: ON`)
- **Prompt**：
  > Distant to midground medieval melee battle clamor outdoors, fighting soldiers grunting and shouting with muffled clashing steel and shields, gritty historical Total War combat crowd bed, no modern words, no music, seamless loop

### 24. `voice_cmd_move_01` — 行军命令短句（"Forward, men! March!"）
- **建议时长**：`2.4s` | **循环**：关
- **Prompt**：
  > A gruff medieval knight commander shouting clearly outdoors with natural breath onset: "Forward, men! March!" Rugged deep weathered male voice on an open battlefield, subtle armor rustle, realistic historical Total War unit acknowledgment, clean fade out, no music

### 25. `voice_cmd_move_02` — 行军命令短句（"Move out! Double time!"）
- **建议时长**：`2.4s` | **循环**：关
- **Prompt**：
  > A stern medieval infantry sergeant barking an order outdoors with natural onset: "Move out! Double time!" Hoarse authoritative male warrior voice on a windy field, grounded gritty medieval atmosphere, clean ending, no music

### 26. `voice_cmd_attack_01` — 进攻冲锋短句（"Charge! Break their lines!"）
- **建议时长**：`2.8s` | **循环**：关
- **Prompt**：
  > A fierce medieval battle commander roaring outdoors with natural onset: "Charge! Break their lines!" followed by a brief gritty roar of armored soldiers rushing forward, authentic Total War medieval combat voice, no music

### 27. `voice_cmd_attack_02` — 进攻冲锋短句（"For honor! Strike them down!"）
- **建议时长**：`2.8s` | **循环**：关
- **Prompt**：
  > A battle-hardened medieval captain shouting fiercely outdoors with natural onset: "For honor! Strike them down!" Deep gravelly male warrior voice echoing softly across an open field, authentic historical warfare, no music

### 28. `voice_cmd_formation` — 变阵短句（"Hold formation! Shields up!"）
- **建议时长**：`2.5s` | **循环**：关
- **Prompt**：
  > A disciplined medieval sergeant commanding his troops outdoors with natural onset: "Hold formation! Shields up!" Firm gritty male voice with subtle metallic shield clank in the background, realistic historical army, no music

### 29. `voice_warcry_01` — 交战冲阵 / 登城 3D 战吼短句（"Stand fast! Show no mercy!"）
- **建议时长**：`2.8s` | **循环**：关
- **Prompt**：
  > A gritty medieval warrior captain shouting over distant combat outdoors with natural onset: "Stand fast! Show no mercy!" Raw hoarse male battle cry with subtle soldiers shouting behind him, authentic medieval warfare, no music

### 30. `voice_warcry_02` — 重整 / 破阵 3D 战吼短句（"Rally to the banner! Hold the line!"）
- **建议时长**：`2.8s` | **循环**：关
- **Prompt**：
  > A resolute medieval commander shouting passionately outdoors with natural onset: "Rally to the banner! Hold the line!" Weathered noble male voice rallying troops on an open battlefield, authentic historical Total War tone, no music

### 31. `voice_grunt_01` — 肉搏挥砍发力低哼（变体 1）
- **建议时长**：`0.9s` | **循环**：关
- **Prompt**：
  > Single gritty male medieval soldier exertion grunt during heavy sword swing in combat, natural breath onset without abrupt pop, raw brief hoarse warrior effort outdoors, dry realistic foley, no music

### 32. `voice_grunt_02` — 肉搏受击闷哼（变体 2）
- **建议时长**：`0.9s` | **循环**：关
- **Prompt**：
  > Single brief rough male warrior battle grunt from taking a heavy blow to armor in melee combat, natural onset without abrupt clip, raw realistic medieval soldier vocalization outdoors, no music

---

## 五、战场补充写实音效（扩展 · 11 条）

### 33. `melee_steel_03` — 兵刃交锋（变体 3 · 铁剑斧盾碰撞）
- **建议时长**：`0.65s` | **循环**：关
- **Prompt**：
  > Single sharp raw medieval iron sword and battle axe blade clash outdoors, brief gritty ringing metal parry with dull armored thud, historical melee combat foley, dry natural decay, no music

### 34. `melee_shield_03` — 战斧重劈木盾（变体 3）
- **建议时长**：`0.6s` | **循环**：关
- **Prompt**：
  > Heavy iron weapon slamming hard into a thick iron-rimmed wooden kite shield in medieval combat, deep cracking oak impact with leather strap rattle, gritty realistic outdoor foley, no music

### 35. `ranged_crossbow_02` — 攻城重弩齐射（变体 2）
- **建议时长**：`0.6s` | **循环**：关
- **Prompt**：
  > Crisp powerful medieval heavy steel crossbow trigger release and taut bowstring snap firing a thick bolt outdoors, dry metallic latch click and sharp zip, realistic historical weapon foley, no music

### 36. `charge_impact_02` — 铁骑冲垮步兵阵（变体 2）
- **建议时长**：`1.05s` | **循环**：关
- **Prompt**：
  > Thunderous heavy armored cavalry smashing into a braced infantry shield line outdoors, crunching timber, clanging steel plate armor, horse snort and heavy chaotic impact thud, realistic medieval war foley, no music

### 37. `arrow_hit_shield` — 箭矢钉入木盾
- **建议时长**：`0.5s` | **循环**：关
- **Prompt**：
  > Single sharp wooden thwack of a medieval war arrow striking and embedding into a thick oak shield outdoors, brief taut shaft vibration, crisp realistic battlefield foley, no music

### 38. `arrow_hit_flesh` — 箭矢命中皮甲/躯体
- **建议时长**：`0.5s` | **循环**：关
- **Prompt**：
  > Short dull heavy impact thud of a medieval arrow piercing leather and chainmail armor outdoors, brief dry realistic combat hit foley, grounded historical warfare, no music

### 39. `pike_brace_counter` — 长枪拒马反骑破冲
- **建议时长**：`0.95s` | **循环**：关
- **Prompt**：
  > Heavy splintering ash wood spear shaft bracing impact against charging armored cavalry outdoors, sharp metallic lance strike, creaking wood and startled horse grunt, realistic medieval anti-cavalry foley, no music

### 40. `gate_ram_hit` — 攻城槌/巨斧撞击城门
- **建议时长**：`1.1s` | **循环**：关
- **Prompt**：
  > Massive heavy timber battering ram slamming into thick iron-bound castle wooden gates outdoors, deep booming hollow oak thud, rattling iron hinges and chains, gritty medieval siege foley, no music

### 41. `gate_break` — 城门轰然击破
- **建议时长**：`1.8s` | **循环**：关
- **Prompt**：
  > Huge fortified medieval castle wooden gate shattering and collapsing inward, violent cracking oak timbers, snapping iron bolts and heavy debris crashing to stone ground, dramatic historical siege foley, no music

### 42. `siege_wall_captured` — 夺取城墙号角欢呼
- **建议时长**：`2.1s` | **循环**：关
- **Prompt**：
  > Short triumphant medieval brass war horn blast followed by a brief gritty roar of victorious armored soldiers seizing a castle battlement outdoors, rugged historical Total War atmosphere, no music

### 43. `skill_battle_buff` — 将领战场主动战技号令
- **建议时长**：`1.35s` | **循环**：关
- **Prompt**：
  > Deep warm medieval animal ox-horn blast blown low outdoors over a brief rolling wooden war drum and armored shields tapping together twice, rugged earthy historical Total War rallying order, low mellow tone, no high whistle, no synth, no music

---

## 六、大地图、城邦与界面交互写实音效（扩展 · 12 条）

由全局单例 [`UIAudio`](../../scripts/view/ui_audio.gd) 自动加载并通过 `play_sfx(cue_id)` 驱动。

### 44. `sfx_coin_trade` — 市集买卖 / 赎卖俘虏
- **建议时长**：`0.85s` | **循环**：关
- **Prompt**：
  > Crisp realistic medieval silver and gold coins clinking together into a heavy leather merchant pouch on a wooden counter, grounded tactile trade foley, dry indoor acoustic, no music

### 45. `sfx_recruit_march` — 村庄征兵 / 酒馆雇佣 / 招降俘虏
- **建议时长**：`0.9s` | **循环**：关
- **Prompt**：
  > Short disciplined stomp of armored boots stepping into formation with subtle rattling chainmail and spear butts striking earth outdoors, medieval troop recruitment foley, no music

### 46. `sfx_upgrade_anvil` — 兵种树晋升进阶
- **建议时长**：`0.95s` | **循环**：关
- **Prompt**：
  > Single ringing blacksmith hammer strike on glowing steel on an iron anvil followed by crisp armor plate buckling, medieval troop upgrade promotion foley, realistic gritty craft sound, no music

### 47. `sfx_quest_accept` — 接取悬赏或城邦委托
- **建议时长**：`0.95s` | **循环**：关
- **Prompt**：
  > Heavy parchment scroll unrolling crisply followed by a firm hot wax seal stamp pressing onto a wooden table, medieval contract and quest acceptance foley, dry intimate recording, no music

### 48. `sfx_quest_complete` — 交付委托 / 悬赏领赏
- **建议时长**：`1.3s` | **循环**：关
- **Prompt**：
  > Crisp wooden medieval acoustic lute playing three warm gentle plucked notes followed by soft silver coins clinking into a leather pouch, subtle grounded historical RPG reward foley, intimate dry acoustic recording, no brass, no synth

### 49. `sfx_level_up` — 英雄加属性 / 专注 / 选定专精
- **建议时长**：`1.15s` | **循环**：关
- **Prompt**：
  > Warm acoustic medieval wooden harp gently strumming a single clean ascending chord with subtle crisp leather book snap, understated grounded historical RPG progression cue, pure acoustic strings, no brass, no horn, no synth

### 50. `sfx_camp_fire` — 野外扎营 / 旅店休养
- **建议时长**：`1.4s` | **循环**：关
- **Prompt**：
  > Warm crackling medieval wooden campfire igniting softly with rustling canvas tent cloth and quiet night air outdoors, grounded army encampment foley, no voices, no music

### 51. `sfx_war_horn_diplomacy` — 效忠宣誓 / 雇佣契约 / 王冠大事
- **建议时长**：`2.3s` | **循环**：关
- **Prompt**：
  > Deep resonant medieval war horn echoing slowly across distant stone castle walls with a low muffled kettle drum roll, solemn feudal diplomacy and declaration of war cue, authentic historical tone, no music

### 52. `sfx_page_turn` — 翻阅大陆百科图鉴
- **建议时长**：`0.55s` | **循环**：关
- **Prompt**：
  > Crisp tactile sound of a thick weathered medieval vellum parchment book page turning cleanly in a quiet library study, dry intimate acoustic foley, no music

### 53. `sfx_save_quill` — 手动保存 / 槽位存档
- **建议时长**：`0.75s` | **循环**：关
- **Prompt**：
  > Brief dry scratch of a goose feather quill pen writing quickly on heavy parchment followed by a soft wooden desk tap, medieval chronicle save game foley, intimate acoustic, no music

### 54. `sfx_map_march_order` — 大地图右键下达行军/追击令
- **建议时长**：`0.55s` | **循环**：关
- **Prompt**：
  > Soft firm thump of a carved wooden army token placed onto a thick parchment campaign map on an oak war table, subtle medieval strategy move order foley, dry crisp, no music

### 55. `sfx_town_enter` — 步入城镇 / 城堡 / 村落
- **建议时长**：`1.0s` | **循环**：关
- **Prompt**：
  > Soft gentle horse hooves slowing to a quiet stop on packed dirt and cobblestone with faint distant medieval village courtyard murmur, calm grounded arrival foley, soft natural fade out, no door slam, no metal clang, no music
