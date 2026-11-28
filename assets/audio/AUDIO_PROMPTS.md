# Calardia 战场音效 ElevenLabs Sound Effects 生成清单

本清单对应 `scripts/view/battle_audio_view.gd` 中的全部 **22 个音效槽位**，专为 [ElevenLabs Sound Effects](https://elevenlabs.io/app/sound-effects) 编写。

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
