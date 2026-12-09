# 《空冕 / The Empty Crown》BGM 生成提示词指南（同类多曲曲池轮播）

本项目的背景音乐由全局单例 [`BgmManager`](../../scripts/view/bgm_manager.gd) 驱动，采用 **「少场景、同类多曲轮播」** 架构：

- **进出城镇、村庄、领主面谈弹窗不切歌**，保持大地图配乐连贯耐听；
- 每个核心场景支持**自动发现同前缀多首变体曲目**（支持无后缀及 `_01` ~ `_10`）：
  - 只有 1 首时：单曲循环；
  - 放入 2 首及以上时：**每次进入该场景随机抽选（不连续重复同一首），播到曲尾前 2.4 秒自动等功率交叉淡入同类型下一首**！
- **即放即用**：将生成好的音频按下方文件名放入 `assets/audio/bgm/`，**无需修改任何代码**即可自动加入曲池。
- **格式与响度规范**：
  - 加载优先级：`.ogg` > `.mp3` > `.wav`（推荐 **Ogg Vorbis 44.1 kHz / 160–192 kbps**）；
  - 响度统一对齐至 **`-14.0 LUFS`**（True Peak `<= -1.0 dBTP`），首尾裁除 >1 秒纯静音，确保淡入淡出和现有核心曲目音量一致。

---

## 一、统一风格与通用参数（Suno / Udio / ElevenLabs Music）

- **美学基调**：粗粝写实的中世纪原声古乐 + 历史管弦乐（*Battle Brothers* / *Medieval II: Total War* / *The Witcher 3* / *骑马与砍杀1*）。
- **Suno 设置**：打开 **Custom Mode** + **Instrumental（纯音乐）**，将每首的 **Style Prompt** 粘贴至 *Style of Music*，并在 *Exclude Styles* 填入通用排除词：
  ```text
  vocals, singing, lyrics, modern drums, electronic, synth, EDM, electric guitar, bass drop, hip hop, pop, trap, dubstep, lo-fi vinyl crackle, abrupt silence, sudden stop
  ```
- **推荐时长**：大地图曲目 `2:00 ~ 2:45`，战斗曲目 `1:50 ~ 2:30`。

---

## 二、核心曲池总览（仅保留真正发生大场景切换的 5 大类）

目前 `assets/audio/bgm/` 已有 5 首基础曲目（每种场景各 1 首）。建议优先为玩家停留最久的 **大地图** 与 **野战** 补充 2～3 首变体形成曲池，其次补充 **攻城战** 与可选 **战时大地图**：

| 场景桶 | 现有基础曲目 | 建议补充变体（放进 `assets/audio/bgm/` 即自动加入轮播） | 优先级 |
| :--- | :--- | :--- | :--- |
| **大地图行军** (`campaign_field`) | `bgm_campaign_field.wav` | `bgm_campaign_field_02`、`bgm_campaign_field_03`、`bgm_campaign_field_04` | **P0 必补** |
| **野战 / 遭遇战** (`battle_field`) | `bgm_battle_field.wav` | `bgm_battle_field_02`、`bgm_battle_field_03` | **P0 必补** |
| **攻城战** (`battle_siege`) | `bgm_battle_siege.wav` | `bgm_battle_siege_02` | **P1 推荐** |
| **战时大地图** (`campaign_war`) | *（未放时自动沿用大地图曲池）* | `bgm_campaign_war`（及可选 `bgm_campaign_war_02`） | **P1 可选** |
| **主菜单 / 加冕终局** | `bgm_main_menu.wav`、`bgm_crown_triumph.wav` | 保持单首标志性主题即可（文末附重制参考 Prompt） | 已有 |

---

## 三、P0 优先补充：大地图曲池（建议补 2～3 首，轮播最解腻）

> 进出城镇、村庄、领主对话均与大地图共用本曲池，因此每首曲目都应**耐听、克制、有旅途与大陆辽阔感**，避免过度激烈或尖锐高频。

### 1. `bgm_campaign_field_02` — 暮秋大道与佣兵行旅（温暖叙事风）
- **情绪与节奏**：G Dorian / 84 BPM；独奏大提琴 + 拨弦鲁特琴 + 轻手鼓，像黄昏行军在麦田与古石桥间，比主曲更舒缓厚重。
- **Style Prompt（直接复制）**：
  ```text
  Grounded medieval sandbox travel instrumental music, warm expressive solo cello and plucked wooden medieval lute melody, gentle wooden recorder accents, soft steady bodhran frame drum pulse, autumn roads and weathered mercenary company marching across feudal plains, authentic European historical acoustic folk like Mount and Blade and Kingdom Come Deliverance, restrained and atmospheric, no vocals, no synths
  ```

### 2. `bgm_campaign_field_03` — 寒风高地与边疆古道（冷峻苍茫风）
- **情绪与节奏**：D Minor / 78 BPM；北欧拉弦琴（Tagelharpa）持续音 + 低沉圆号远鸣 + 竖琴点缀，带北方山隘与雪原行军的冷冽史诗感。
- **Style Prompt（直接复制）**：
  ```text
  Atmospheric medieval northern frontier overland map instrumental score, raw bowed tagelharpa and warm contrabass drone, sparse delicate acoustic harp arpeggios, distant noble French horn phrases, subtle muffled marching snare brush, misty highland passes and winter borderlands mood like The Banner Saga and Battle Brothers, brooding yet calm for long listening, no vocals, no synths
  ```

### 3. `bgm_campaign_field_04` — 商道驼铃与远境长风（开阔异域融合风）
- **情绪与节奏**：A Dorian / 92 BPM；中世纪鲁特琴与乌德琴/古提琴呼应，轻快框鼓律动，带跨国跑商、草原与沙海交界的大陆辽阔感。
- **Style Prompt（直接复制）**：
  ```text
  Expansive medieval continental trade road and steppe travel instrumental music, acoustic medieval lute and resonant oud interplay, soaring warm viola melody, light rhythmic frame drum and hand percussion pulse, vast rival kingdoms and sunlit frontier caravans atmosphere like Medieval II Total War campaign map, grounded earthy acoustic mix, no vocals, no synths
  ```

---

## 四、P0 优先补充：野战 / 遭遇战曲池（建议补 2 首，每场换曲）

> 每次进入野外会战自动随机抽选且不连播同一首；长战斗曲终自动无缝淡入另一首。

### 4. `bgm_battle_field_02` — 急袭游击与骑兵迂回（快节奏紧凑风）
- **情绪与节奏**：E Minor / 128 BPM；更偏向拉弦急奏与手鼓推进，适合骑射拉扯、侧翼包抄和中小规模遭遇战，与原版厚重管弦野战形成鲜明节奏反差。
- **Style Prompt（直接复制）**：
  ```text
  Gritty fast-paced medieval battlefield combat instrumental music, driving acoustic war frame drums and wooden percussion, aggressive staccato fiddle and rhythmic low cello ostinato, raw bowed tagelharpa and fierce brass stabs, swift cavalry flanking and mercenary clash energy like Battle Brothers and The Witcher 3, tight relentless acoustic combat groove, no vocals, no electronic synths
  ```

### 5. `bgm_battle_field_03` — 铁甲盾墙与焦土死战（沉重压迫会战风）
- **情绪与节奏**：D Minor / 102 BPM；重战鼓、铜管号角齐鸣与厚重低音弦乐，强调正面方阵死磕、长枪拒马和决战压迫感。
- **Style Prompt（直接复制）**：
  ```text
  Heavy relentless medieval pitched battle orchestral instrumental score, booming deep war drums and pounding kettledrums, fierce low brass trombone and French horn calls, grinding dark cello and double bass riffs, clashing iron shield walls and brutal medieval warfare intensity like Medieval II Total War, raw historical acoustic orchestra, no vocals, no synths
  ```

---

## 五、P1 推荐补充：攻城战变体 & 可选战时大地图

### 6. `bgm_battle_siege_02` — 暗夜云梯与破门强攻（攻城战第 2 首）
- **情绪与节奏**：C Minor / 94 BPM；铁砧金属敲击 + 低音重鼓 + 压迫铜管，突出夜袭登城与城门混战的窒息张力。
- **Style Prompt（直接复制）**：
  ```text
  Brutal dark medieval castle siege assault instrumental orchestral music, crushing slow war drums with stark iron anvil strikes, ominous dark low brass swells, urgent tense string tremolos and heavy cello ostinato, scaling ladders and battering ram storming stone walls, gritty high-stakes historical warfare atmosphere, no vocals, no synths
  ```

### 7. `bgm_campaign_war`（可选）— 王国交战 / 围城期间的大地图
- **触发时机**：玩家所属王国处于战争状态或正在围城时自动切入（可放 `bgm_campaign_war` + `bgm_campaign_war_02` 轮播；不放则自动沿用大地图曲池）。
- **调式与节奏**：D Minor / 86 BPM；压低旋律亮色、加入稳健低沉的军鼓步伐与远方战号。
- **Style Prompt（直接复制）**：
  ```text
  Dark tense medieval strategy war campaign map instrumental score, low brooding cello ostinato, deep steady marching war drums, distant muted brass horn swells, subtle hurdy-gurdy drone and dark viola harmony, grim historical Total War wartime march atmosphere, restrained ominous tension suitable for long strategy sessions, no vocals, no synths
  ```

---

## 六、现有 5 首核心曲目参考 Prompt（如需未来统一音色重制）

若未来希望用同一 AI 音乐模型统一重制现有 5 首 `.wav`（放入同名 `.ogg` 即可自动覆盖）：

1. **`bgm_main_menu`**（主菜单 · 空冕之世）：
   ```text
   Iconic dark noble medieval grand strategy main title theme instrumental, haunting solo cello introducing a memorable tragic motif, joined by French horns, sweeping dark strings, medieval lute and slow deep war drums, fallen empire empty throne atmosphere like Mount and Blade and Total War, rich historical acoustic orchestra, no vocals, no synths
   ```
2. **`bgm_campaign_field`**（大地图主曲）：
   ```text
   Grounded medieval sandbox overland map exploration instrumental music, weathered acoustic lute and cello melody, warm wooden flute accents, gentle steady travel frame drum pulse, vast feudal continent of six rival kingdoms, adventurous yet gritty historical atmosphere, no vocals, no synths
   ```
3. **`bgm_battle_field`**（野战主曲）：
   ```text
   Epic gritty medieval pitched field battle orchestral instrumental music, thunderous medieval war drums, fierce low brass horn calls, urgent driving string ostinatos and battle cymbals, clashing heavy cavalry and shield walls like Medieval II Total War, raw historical warfare intensity, no vocals, no electronic synths
   ```
4. **`bgm_battle_siege`**（攻城战主曲）：
   ```text
   Heavy relentless medieval castle siege warfare instrumental orchestral music, crushing slow war drums and anvil metallic percussion hits, ominous dark brass trombone blasts, aggressive low cello and contrabass ostinato, scaling siege ladders and battering ram assault atmosphere, brutal high-stakes historical battle score, no vocals, no synths
   ```
5. **`bgm_crown_triumph`**（加冕终局）：
   ```text
   Grand ceremonial medieval coronation triumph instrumental orchestral score, majestic brass fanfare and full sweeping strings, triumphant timpani rolls and noble cathedral organ undertones, hard-won unification of six kingdoms under one crown, deeply stirring historical finale, no vocals, no synths
   ```
