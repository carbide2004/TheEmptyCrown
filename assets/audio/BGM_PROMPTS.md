# 《空冕 / The Empty Crown》BGM 生成提示词指南（AI 音乐即放即用）

本项目的背景音乐由全局单例 [`BgmManager`](../../scripts/view/bgm_manager.gd) 统一驱动，支持**双声道等功率平滑交叉淡入淡出**、**自动循环**与**多级回退链**。

只要将生成好的音频按本文档的 **文件名** 放入：

```text
e:\Workplace_Tanhaowen\calardia\assets\audio\bgm\
```

**无需修改任何代码**，游戏运行时会自动发现并切换对应场景的 BGM；尚未放入的曲目会自动回退到现有核心曲目（零报错、无静音断档）。

- **支持格式与加载优先级**：`.ogg` > `.mp3` > `.wav`（推荐使用 **Ogg Vorbis 44.1 kHz / 160–192 kbps** 兼顾体积与音质，或直接放 `.mp3` / `.wav`）。
- **循环处理**：`BgmManager` 会在加载时自动为 `.ogg` / `.mp3` / `.wav` 启用循环播放。
- **响度建议**：若使用 Audacity / ffmpeg 后期整理，建议统一归一化至 **`-14 LUFS`**（峰值 `-1.0 dBTP`），并在首尾避免超过 1 秒的纯静音段，以保证循环衔接与交叉淡化自然。

---

## 一、统一听觉风格与通用参数（生成前必读）

《空冕》的美术是粗粝写实的中世纪厚涂绘本风（*Battle Brothers* / *The Banner Saga* / *骑马与砍杀*），配乐需保持**纯原声古乐器 + 历史写实管弦乐**的统一质地：

- **推荐工具**：**Suno (v4 / v4.5 / v5)**、**Udio**、**ElevenLabs Music**、**Stable Audio**。
- **Suno 设置建议**：
  - 打开 **Custom Mode（自定义模式）**，开启 **Instrumental（纯音乐，无歌词）**。
  - 将每首曲目下的 **Style / Prompt** 直接粘贴到 *Style of Music* 框；若平台支持 *Exclude Styles*，粘贴下方的通用排除词。
  - 建议长度：`1:45 ~ 2:45`（大地图/城镇曲目更耐听；战后结算曲目 `0:50 ~ 1:30` 即可）。
- **通用排除词（Exclude Styles / Negative Prompt，所有曲目共用）**：
  ```text
  vocals, singing, lyrics, modern drums, electronic, synth, EDM, electric guitar, bass drop, hip hop, pop, trap, dubstep, lo-fi vinyl crackle, abrupt silence, sudden stop
  ```

---

## 二、当前曲库状态与优先级总览

目前 `assets/audio/bgm/` 已有 **5 首基础核心曲目**：
`bgm_main_menu.wav`、`bgm_campaign_field.wav`、`bgm_battle_field.wav`、`bgm_battle_siege.wav`、`bgm_crown_triumph.wav`。

建议按 **P0 → P1 → P2** 顺序逐步补充（每补一首立刻生效）：

| 优先级 | 文件名（不含后缀） | 触发场景 | 未补充时的自动回退 | 推荐时长 |
| :--- | :--- | :--- | :--- | :--- |
| **P0** | `bgm_town_tavern` | 进入六国城镇（市集 / 酒馆 / 悬赏） | `bgm_campaign_field` | 2:00–2:30 |
| **P0** | `bgm_campaign_war` | 玩家所属王国交战中或正在围城时的大地图 | `region_*` → `bgm_campaign_field` | 2:00–2:30 |
| **P0** | `bgm_battle_skirmish` | 村庄劫掠 / 小规模遭遇战（总兵力 < 120） | `bgm_battle_field` | 1:45–2:15 |
| **P0** | `bgm_court_diplomacy` | 城堡大厅 / 领主面谈 / 效忠与外交 | `bgm_campaign_field` | 2:00–2:30 |
| **P1** | `bgm_region_aurelia` | 大地图行军至 **奥瑞恩王国** 腹地 | `bgm_campaign_field` | 2:00–2:30 |
| **P1** | `bgm_region_greystone` | 大地图行军至 **格雷石共和国** 山地 | `bgm_campaign_field` | 2:00–2:30 |
| **P1** | `bgm_region_valgard` | 大地图行军至 **瓦尔加盟邦** 北海峡湾 | `bgm_campaign_field` | 2:00–2:30 |
| **P1** | `bgm_region_frostmarch` | 大地图行军至 **霜原公国** 北境冻原 | `bgm_campaign_field` | 2:00–2:30 |
| **P1** | `bgm_region_ashland` | 大地图行军至 **阿什兰汗国** 东境草原 | `bgm_campaign_field` | 2:00–2:30 |
| **P1** | `bgm_region_solari` | 大地图行军至 **日轮苏丹国** 南境沙海 | `bgm_campaign_field` | 2:00–2:30 |
| **P2** | `bgm_village_peace` | 进入乡村（征募志愿兵 / 村落事务） | `bgm_town_tavern` → `bgm_campaign_field` | 1:45–2:15 |
| **P2** | `bgm_campaign_night` | 大地图深夜行军（20:30–05:30，非战时） | `region_*` → `bgm_campaign_field` | 2:00–2:30 |
| **P2** | `bgm_battle_victory` | 战斗胜利结算界面（放文件后自动接管） | 播放胜利号角短音效后渐静 | 1:00–1:30 |
| **P2** | `bgm_battle_defeat` | 战斗落败结算界面（放文件后自动接管） | 播放败北短音效后渐静 | 1:00–1:30 |

---

## 三、P0 核心优先补充（4 首 · 体感提升最大）

### 1. `bgm_town_tavern` — 城镇市集与酒馆
- **氛围定位**：温暖、粗粝、带木头与炉火气息的中世纪城镇酒馆与集市，既轻松可长听，又不失乱世佣兵的江湖感（参考 *骑砍* 酒馆 / *巫师3* 诺维格瑞）。
- **调式与速度**：D Dorian / 96–104 BPM，中速轻快摇摆。
- **Prompt（直接复制）**：
  ```text
  Warm rustic medieval tavern and market town instrumental music, lively plucked wooden lute melody, acoustic folk fiddle, gentle medieval recorder flute, soft bodhran frame drum and tambourine pulse, cozy weathered European historical RPG atmosphere like Mount and Blade and Kingdom Come Deliverance, intimate acoustic wood room recording, seamless steady rhythm, no vocals, no modern instruments
  ```

### 2. `bgm_campaign_war` — 战时大地图行军（王国宣战 / 围城期间）
- **氛围定位**：冷峻、压迫、山雨欲来的战时行军氛围，提醒玩家各国主力正在集结厮杀，但保留大地图战略思考所需的克制与呼吸感。
- **调式与速度**：D Minor / 84–90 BPM，低沉稳健的军鼓步伐。
- **Prompt（直接复制）**：
  ```text
  Dark tense medieval strategy war campaign map instrumental score, low brooding cello ostinato, deep steady marching war drums, distant muted brass horn swells, subtle hurdy-gurdy drone and dark viola harmony, grim historical Total War and Battle Brothers wartime march atmosphere, restrained ominous tension, continuous steady flow for looping, no vocals, no synths
  ```

### 3. `bgm_battle_skirmish` — 小规模遭遇战 / 剿匪 / 劫村
- **氛围定位**：比正规野战更干脆、紧迫、近身短兵相接的游击节奏，以弦乐急奏、手鼓与拉弦古乐为主，突出快节奏小队拉扯。
- **调式与速度**：E Minor / 124–134 BPM，紧凑敏捷。
- **Prompt（直接复制）**：
  ```text
  Gritty fast-paced medieval skirmish combat instrumental music, driving acoustic frame drums and wooden percussion, aggressive staccato fiddle and rhythmic cello riffs, raw medieval bowed tagelharpa and plucked lute tension, swift bandit ambush and mercenary clash atmosphere like Battle Brothers and The Witcher 3, tight energetic acoustic battle groove, seamless loopable energy, no vocals, no electronic synths
  ```

### 4. `bgm_court_diplomacy` — 城堡王廷 / 领主外交面谈
- **氛围定位**：庄重、克制、暗流涌动的封建贵族厅堂，石墙冷烛、封臣效忠与权谋试探的厚重质感。
- **调式与速度**：A Minor / 68–76 BPM，舒缓庄严。
- **Prompt（直接复制）**：
  ```text
  Solemn medieval royal court and feudal diplomacy chamber instrumental music, noble acoustic harp arpeggios, mournful solo cello and warm viola counterpoint, restrained medieval wooden lute and low brass pedal notes, dignified stone castle hall acoustics, historical intrigue and sworn fealty atmosphere, calm poised tension, no vocals, no percussion heavy hits, no synths
  ```

---

## 四、P1 六国大地图区域主题曲（6 首 · 跨国行军自动淡入淡出）

当玩家在大地图跨越国境线时，`CampaignView` 每 1.5 秒自动检测当前坐标所属王国，通过 `BgmManager.play_context("region_<faction>", 2.2)` 平滑淡入对应国别主题曲。

### 5. `bgm_region_aurelia` — 奥瑞恩王国（中部平原 · 骑士封建旧帝国）
- **色彩与意象**：绯红与古金、麦浪谷地、衰落却犹存骑士荣耀的旧日王冠。
- **核心乐器**：圆号、大提琴、中世纪鲁特琴、克制行军鼓。
- **调式与速度**：G Dorian / 86 BPM。
- **Prompt（直接复制）**：
  ```text
  Noble weathered medieval European plains travel instrumental music, warm French horn motif, expressive solo cello and plucked medieval lute, gentle rolling snare drum march, golden autumn fields and fading knightly chivalry atmosphere, grounded historical orchestral folk score like Medieval II Total War, melodic and dignified, seamless loopable flow, no vocals, no synths
  ```

### 6. `bgm_region_greystone` — 格雷石共和国（西南山地 · 城邦长枪弩手）
- **色彩与意象**：森绿与黑铁、陡峭石岭、工匠行会、冷硬有序的山地共和国。
- **核心乐器**：木管双簧管/哨笛、低音拨弦、曼陀林/鲁特琴、硬朗手鼓与弦乐拨奏。
- **调式与速度**：C Dorian / 92 BPM。
- **Prompt（直接复制）**：
  ```text
  Resolute medieval alpine highland republic travel instrumental music, crisp wooden oboe and medieval flute melody over disciplined pizzicato strings, rhythmic Renaissance lute and steady mountain march drum, sturdy stone mountain passes and proud free city-state guild atmosphere, earthy European historical chamber folk, clean acoustic mix, no vocals, no synths
  ```

### 7. `bgm_region_valgard` — 瓦尔加盟邦（西北峡湾 · 盾墙维京氏族）
- **色彩与意象**：霜蓝与银灰、冷雾峡湾、松林长船、粗犷坚韧的北方重步氏族。
- **核心乐器**：北欧拉弦琴（Tagelharpa / Nyckelharpa）、深沉牛角号、兽皮框鼓、低音提琴。
- **调式与速度**：D Minor / 82 BPM。
- **Prompt（直接复制）**：
  ```text
  Gritty Nordic medieval coastal fjord travel instrumental music, raw bowed tagelharpa and nyckelharpa drone, deep weathered wooden war horn calls, heavy slow hide frame drum heartbeat, cold northern sea wind mood and fierce shield-wall clan pride, authentic Viking historical folk score like The Banner Saga and Wardruna acoustic style, dark atmospheric, no vocals, no synths
  ```

### 8. `bgm_region_frostmarch` — 霜原公国（北境雪原 · 长弓与冻土贵族）
- **色彩与意象**：深梅紫与雪白、无垠白桦林与雪原、清冷孤傲的斯拉夫/东欧风寒境公国。
- **核心乐器**：独奏小提琴/中提琴、巴拉莱卡或古拨弦、风笛/木笛持续音、稀疏空灵钟声。
- **调式与速度**：F# Minor / 76 BPM。
- **Prompt（直接复制）**：
  ```text
  Melancholic snowy medieval Slavic winter principality travel instrumental music, haunting solo violin and warm dark cello over quiet acoustic gusli harp arpeggios, sparse distant frost chimes and soft low drum pulse, vast frozen birch forest and noble stoic endurance atmosphere, gritty Eastern European historical folk orchestral, restrained cold beauty, no vocals, no synths
  ```

### 9. `bgm_region_ashland` — 阿什兰汗国（东境草原 · 游牧骑射汗庭）
- **色彩与意象**：赤陶与沙金、烈风草海、弯弓骏马、苍茫驰骋的草原汗国。
- **核心乐器**：马头琴（Morin Khuur）、冬不拉拨弦、萨满手鼓（类似马蹄节奏）、苍凉笛声。
- **调式与速度**：A Minor Pentatonic / 104 BPM（三连音/马蹄律动）。
- **Prompt（直接复制）**：
  ```text
  Expansive medieval Central Asian steppe nomadic travel instrumental music, resonant morin khuur horsehead fiddle melody, fast rhythmic dombra plucked lute gallop, driving shamanic frame drum hooves pulse, airy reed flute over open windswept grasslands, rugged Mongolian and Turkic historical equestrian atmosphere, earthy authentic acoustic folk, no vocals, no throat singing, no synths
  ```

### 10. `bgm_region_solari` — 日轮苏丹国（南境沙海 · 铁骑与商路绿洲）
- **色彩与意象**：赭黄与象牙白、烈日商队、弯刀重骑与高耸砂岩城墙。
- **核心乐器**：乌德琴（Oud）、卡农琴（Qanun）、奈伊笛（Ney）、达布卡鼓（Darbuka）与中东弦乐。
- **调式与速度**：D Phrygian Dominant / 94 BPM。
- **Prompt（直接复制）**：
  ```text
  Majestic medieval desert sultanate caravan and oasis travel instrumental music, expressive acoustic oud and shimmering qanun zither melody, breathy wooden ney flute, intricate darbuka and riq hand percussion, warm low strings drone, sun-baked golden dunes and proud desert cavalry empire atmosphere, authentic Middle Eastern historical acoustic score, no vocals, no synths
  ```

---

## 五、P2 氛围与结算扩展（4 首 · 锦上添花）

### 11. `bgm_village_peace` — 乡村田园（进入村庄）
- **氛围定位**：比城镇酒馆更安静质朴，带田野晨雾与木屋炊烟的乡土气息。
- **调式与速度**：G Major / Mixolydian，78 BPM。
- **Prompt（直接复制）**：
  ```text
  Gentle rustic medieval countryside village instrumental music, soft acoustic wooden lute and simple folk harp, tender pastoral wooden whistle melody, light warm cello sustain, peaceful humble rural farmstead and morning mist atmosphere, intimate historical acoustic folk like Kingdom Come Deliverance, calm soothing, no vocals, no percussion, no synths
  ```

### 12. `bgm_campaign_night` — 大地图深夜扎营与夜行（20:30–05:30）
- **氛围定位**：静谧、幽暗、略带荒野不安的守夜篝火感，适合夜间行军与扎营。
- **调式与速度**：C Minor / 64 BPM。
- **Prompt（直接复制）**：
  ```text
  Quiet atmospheric medieval night march and watchfire camp instrumental music, sparse delicate acoustic harp and muted lute notes, deep warm solo cello long tones, faint dark string harmonic pad, still starlit wilderness with subtle lurking danger, moody historical RPG night exploration score, ultra-restrained and hypnotic, no vocals, no drums, no synths
  ```

### 13. `bgm_battle_victory` — 战后大捷结算
- **氛围定位**：浴血苦战后的沉稳荣耀，庄严但不浮夸，留有战损后的沧桑感。
- **调式与速度**：D Major / 84 BPM，建议时长 `1:00–1:30`。
- **Prompt（直接复制）**：
  ```text
  Solemn triumphant medieval battlefield victory instrumental fanfare and theme, noble French horns and warm brass chorale rising over soaring acoustic strings and steady ceremonial kettle drums, earned hard-fought historical victory with bittersweet dignity like Total War, rich orchestral acoustics, no vocals, no modern synths
  ```

### 14. `bgm_battle_defeat` — 战败溃退结算
- **氛围定位**：苍凉、沉痛、余烬未熄的残兵败阵，大提琴与低音木管勾勒落败氛围。
- **调式与速度**：D Minor / 60 BPM，建议时长 `1:00–1:30`。
- **Prompt（直接复制）**：
  ```text
  Mournful somber medieval battlefield defeat instrumental elegy, weeping solo cello melody over hollow low string drone, faint distant muffled funeral drum beats, desolate smoky field after a lost battle, bleak historical tragic atmosphere like The Banner Saga, deeply restrained and emotional, no vocals, no synths
  ```

---

## 六、现有 5 首核心曲目参考 Prompt（如需重制或替换风格）

当前 `assets/audio/bgm/` 中已有以下 5 首 `.wav`，若未来希望用同一 AI 模型重新统一母带音色，可直接用下列 Prompt 生成并覆盖（放 `.ogg` 或 `.mp3` 即可自动覆盖同名 `.wav`）：

1. **`bgm_main_menu`** — 主菜单主题（空冕之世）：
   ```text
   Iconic dark noble medieval grand strategy main title theme instrumental, haunting solo cello introducing a memorable tragic motif, joined by French horns, sweeping dark strings, medieval lute and slow deep war drums, fallen empire empty throne atmosphere like Mount and Blade and Total War, rich cinematic historical acoustic orchestra, no vocals, no synths
   ```
2. **`bgm_campaign_field`** — 通用大地图行军主题：
   ```text
   Grounded medieval sandbox overland map exploration instrumental music, weathered acoustic lute and cello melody, warm wooden flute accents, gentle steady travel frame drum pulse, vast feudal continent of six rival kingdoms, adventurous yet gritty historical atmosphere, seamless loopable energy, no vocals, no synths
   ```
3. **`bgm_battle_field`** — 大规模野战会战主题：
   ```text
   Epic gritty medieval pitched field battle orchestral instrumental music, thunderous taiko and medieval war drums, fierce low brass horn calls, urgent driving string ostinatos and dramatic battle cymbals, clashing heavy cavalry and shield walls like Medieval II Total War, raw historical warfare intensity, seamless combat momentum, no vocals, no electronic synths
   ```
4. **`bgm_battle_siege`** — 攻城战主题：
   ```text
   Heavy relentless medieval castle siege warfare instrumental orchestral music, crushing slow war drums and anvil metallic percussion hits, ominous dark brass trombone blasts, aggressive low cello and contrabass ostinato, scaling siege ladders and battering ram assault atmosphere, brutal high-stakes historical battle score, no vocals, no synths
   ```
5. **`bgm_crown_triumph`** — 加冕终局 / 统一大陆主题：
   ```text
   Grand ceremonial medieval coronation triumph instrumental orchestral score, majestic brass fanfare and full sweeping strings, triumphant timpani rolls and noble cathedral pipe organ undertones, hard-won unification of six kingdoms under one crown, deeply stirring historical finale, no vocals, no synths
   ```
