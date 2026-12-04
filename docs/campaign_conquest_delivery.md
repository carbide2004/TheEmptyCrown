# 版图战争交付记录 · v0.14.0

路线图中的驻军、围城、领土、领主、军团、经济和终局均已接入同一战役。旧存档按缺失字段逐步补齐，世界存档版本为 11；空驻军、已有封地与已保存的版图不会被当作缺失数据重置。

| 批次 | 本地提交 | 主要模块 / 配置 | 实机验收截图（本地目录） |
|---|---|---|---|
| A · 驻军 | `9441276` | `campaign_garrison.gd`、`rules.garrison`：编制、补员、转移、周薪、侦察 | `01_garrison_map.png` |
| B · 围城 | `81c543a` | `campaign_sieges.gd`、`rules.siege`：营地、进度、守军损耗、总攻、自动结算 | `02_siege_camp.png` |
| B2 · 战场 | `7d980a2`、`f7affba`、`adbebb7`、`a988254` | `siege_layout.gd`、`village_layout.gd`、`battle_templates.json`、`rules.village_raids`：地形、部署、城门、目标、主动劫掠与驰援 | `03_standard_template_map.png` 至 `06_village_defense.png` |
| C · 易主 | `d658aec` | `campaign_conquest.gd`、`rules.conquest` 和村庄 `bound_to`：领土、封地、税薪、灭国；提交说明附 51 个村庄的绑定距离 | `07_fief_transfer_map.png`、`08_kingdom_overview.png` |
| D · AI 攻城 | `a4391aa` | `campaign_war_ai.gd`、`rules.war_ai`：选址、驻防、解围、友军围城、再攻冷却 | `09_allied_siege_map.png` |
| E · 领主 | `2581a2f` | `campaign_lord_relations.gd`、`heroes.json` 性格、`lord_dialogue.json`：私人关系、打听、赠礼与俘虏交涉 | `10_lord_dialogue.png` |
| F · 军团 | `2b8c3ee` | `campaign_armies.gd`、`rules.army`：影响力、领主响应、跟随、后备和 AI 元帅 | `11_army_deployment.png` |
| G · 经济 | `4da8dc9` | `campaign_fief_economy.gd`、`buildings.json`、`rules.fief_economy`：建设、工坊、商队；城墙影响围城 | `12_fief_economy.png`、`13_economy_map.png` |
| H · 王冠 | `5ada931` | `campaign_crown.gd`、`campaign_endings.json`：独立、旗帜、分封、策反、王国外交和三个可继续游玩的终局 | `14_custom_flag_map.png`、`15_ending.png` |

截图集中在本地忽略目录 `build/_shots/campaign_v0140/`，原尺寸为 1280×720 或 1600×900。围城交互参考《骑马与砍杀 2：霸主》的操作顺序：据点菜单选扎营，大地图显示阶段与进度，准备完成后可亲自指挥或自动结算。游戏继续沿用现有手绘界面。

验证：`pwsh -File tools/run_tests.ps1 -Mode fast` 通过 31/31；`-Mode full -FuzzActions 100` 通过 40/40，含三组各 100 次随机操作、战场与战役回归，以及 365 天无人干预模拟。额外种子 101 在 365 天内有 29 次城池易主、21 次成功劫掠，六国均存续；每日曲线见 `16_campaign_year.png`。集成版本的建国、领主招揽、终局和继续游玩已重新实机验证。Windows 发布包包含内嵌资源，可从 `build/TheEmptyCrown_v0.14.0.exe` 启动，文件版本为 `0.14.0.0`。

当前版本以步兵近身破门代替专用攻城槌。未部署的后备保留在原部队，不在战斗中分波次生成；玩家可用领主俘虏换取赎金。
