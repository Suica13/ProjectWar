# 0079 T2 与 0083 武器特效核对表

按基础套件、已保存的编辑器配置及变形后的可用武器编号去重。每行列出首个装备样本的原配置和共用预设。重复闪光指同一次射击在同一发射点遍历多个旧开火事件。独立炮位仍各自发射。

“依赖旧名称匹配”包括原本能走新版绘制的武器。保留旧事件名称用于声音和兼容，渲染由预设接管。格斗和照射仍使用各自的专用渲染器。
## 处理范围

共 152 台机体，328 个可用武器编号。按改造前第一个问题归类，旧开火 25 项，旧弹道或旧特效 18 项，旧命中 4 项，同枪口多次闪光 95 项。另有 109 项依靠旧名称匹配，6 项原本已有预设，格斗与照射专用 71 项。

现有 256 个使用射击预设的武器编号、7 种长照射、1 种全周短照射、64 种格斗。仅 G3 高达装备的 EF_BeamSaber_AF_Charge 开放高出力格斗。

- 大扎姆腰炮一次扣热、同时发射，每个方向独立判断掩体。每路预警 0.36 秒，发射 0.20 秒，三次判定合计基础光束伤害 3000、DP 150。
- 大扎姆、GP03D 和 AMX-002 的同源主炮以单一大弹体飞行。原素材的起、中、末三段仅为显示拆分。单发基础伤害 13500 光束加 4500 穿透光束。单独的持续照射槽保留。
- G3 主武器重复按当前槽位，副武器按 X 切换高出力。满蓄默认 2 秒，释放使用该武器收尾攻击，伤害乘 2，突进距离乘 1.5，追加 0.25 秒后摇。
- 导入入口为 [t2-weapon-fx.mjs](../tools/t2-weapon-fx.mjs)。可用 [套件扫描](../tests/t2_fx_catalog.gd) 和 [训练场测试](../tests/t2_fx_revision.gd) 回归。

## 复用短照射和大型弹

1. 在武器编辑器的「子弹」中，将普通光束枪或光束狙击枪的「光束发射模板」改为「短照射」。调节束宽、持续时间、判定次数、预警和速度。切回「独立射弹」会恢复原射弹外观。束头速度沿用武器本身的速度设置。
2. 选择「当前炮口」时可设置扫射角速度，已离膛的部分沿各自的发射方向飞行。多炮口武器也可选「多炮口同时发射」，按炮口顺序填写相对机头的角度，顺时针为正。一次扣热，每个炮口各自分摊一份伤害与 DP。
3. 数据模板为 `shortBeam`。单炮口只需 `{"enabled":true}`，默认预警 0.36 秒、持续 0.20 秒、宽度 9、3 次判定。全周阵列的 `angles` 必须与 `muzzle.mounts` 一一对应，数量不符时回退到当前炮口。完整例子见[大扎姆腰炮](../data/library/weapons/ZN_MA_08_AA_BeamCannon/weapon.json)。
4. 超大型光束弹选「独立射弹」。在「射击特效」中将开火、射弹、命中分别设为高能脉冲迸发、超大型光束弹、电弧崩散。三项对应的 `visualFx` 值均为 `beam_magnum`。长椭圆弹体与电弧跟随弹头，命中后尾部继续前进并收束，单次伤害不受绘制长度影响。

## 逐项对照


| 原先路径 | 武器及编号 | 涉及机体 | 原开火 / 原命中 | 开火 → 弹道 → 命中 |
|---|---|---|---|---|
| 旧弹道或旧特效 | 对空机枪 [AlbionClass_Turret_AA_2](../data/library/weapons/AlbionClass_Turret_AA_2/weapon.json) | 阿鲁比昂 | Beam_Fire_1_Pink_S / Beam_Hit_1_S_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 旧弹道或旧特效 | 腕部榴弹发射器 [Common_ArmGL](../data/library/weapons/Common_ArmGL/weapon.json) | 强人加农型、高达6号机 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 加农炮 → 加农炮 |
| 旧弹道或旧特效 | 腕部榴弹发射器 [Common_ArmGL_L](../data/library/weapons/Common_ArmGL_L/weapon.json) | 全装甲高达七号机、高达7号机 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 加农炮 → 加农炮 |
| 旧弹道或旧特效 | 腕部榴弹发射器 [Common_ArmGrenadeLauncher](../data/library/weapons/Common_ArmGrenadeLauncher/weapon.json) | 勇士［VD］ | GBO2_MS_14G_VD_BZ_Fire_1 / Explosion_Hit_1_XS | 导弹 → 加农炮 → 加农炮 |
| 旧弹道或旧特效 | 机枪下挂榴弹 [EF_90mmMG_79D_GL](../data/library/weapons/EF_90mmMG_79D_GL/weapon.json) | 吉姆寒冷地带式样 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 加农炮 → 加农炮 |
| 旧弹道或旧特效 | 下挂榴弹发射器 [EF_FA_78_2_FrameLauncher_GL](../data/library/weapons/EF_FA_78_2_FrameLauncher_GL/weapon.json) | 重高达 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 加农炮 → 加农炮 |
| 旧弹道或旧特效 | 核弹头导弹货柜 [EF_GP_03D_MSL_ASP](../data/library/weapons/EF_GP_03D_MSL_ASP/weapon.json) | 高达试作3号机[石斛兰] | BZ_Fire_1 / Nuke_Hit_1 | 火箭筒 → 导弹 → 火箭筒 |
| 旧弹道或旧特效 | 机枪下挂榴弹 [EF_RGM_79S_MG_GL](../data/library/weapons/EF_RGM_79S_MG_GL/weapon.json) | 吉姆 斯巴达 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 加农炮 → 加农炮 |
| 旧弹道或旧特效 | 核弹轰炸 [EF_RX_78GP02A_Bombing_Nuke](../data/library/weapons/EF_RX_78GP02A_Bombing_Nuke/weapon.json) | 高达试作2号机 | Railgun_Fire_1_Yellow / Nuke_Hit_1 | 火箭筒 → 导弹 → 火箭筒 |
| 旧弹道或旧特效 | 机枪下挂榴弹 [ZN_120mmMGWithGrenadeLauncher_GL](../data/library/weapons/ZN_120mmMGWithGrenadeLauncher_GL/weapon.json) | 扎古II高机动型R-2、扎古II高机动型R-2[强尼专用机]、多瓦吉 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 加农炮 → 加农炮 |
| 旧弹道或旧特效 | 有线浮游炮 [ZN_MAN_03_Funnel](../data/library/weapons/ZN_MAN_03_Funnel/weapon.json) | 布劳布罗 | Beam_Fire_1_Pink / Beam_Hit_2_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 旧弹道或旧特效 | 浮游炮 [ZN_MAN_08_Funnel](../data/library/weapons/ZN_MAN_08_Funnel/weapon.json) | 艾尔美斯 | Beam_Fire_1_Pink / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 旧弹道或旧特效 | 机枪下挂榴弹 [ZN_MMP80MG_Kai_GL](../data/library/weapons/ZN_MMP80MG_Kai_GL/weapon.json) | 扎古II改[指挥官式样]、力克大魔II、多瓦兹、勇士高机动型、勇士高机动型[强尼专用机]、勇士加农、勇士陆战型、加里波第α | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 加农炮 → 加农炮 |
| 旧弹道或旧特效 | 光束炮 [ZN_MSM_03C_BG](../data/library/weapons/ZN_MSM_03C_BG/weapon.json) | 高战蟹 | Beam_Fire_1_Blue_S / Beam_Hit_1_Blue | 光束 → 光束枪 → 光束枪 · Blue |
| 旧弹道或旧特效 | 光束炮 [ZN_MSM_07E_BG](../data/library/weapons/ZN_MSM_07E_BG/weapon.json) | 实验型魔蟹 | Beam_Fire_1_Blue_S / Beam_Hit_1_Blue | 光束 → 光束枪 → 光束枪 · Blue |
| 旧弹道或旧特效 | 有线浮游炮 [ZN_MSN_01_HandFunnel](../data/library/weapons/ZN_MSN_01_HandFunnel/weapon.json) | 高机动型塞可缪搭载实验型扎古 | Beam_Fire_1_Pink / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 旧弹道或旧特效 | 有线浮游炮 [ZN_MSN_02_HandFunnel](../data/library/weapons/ZN_MSN_02_HandFunnel/weapon.json) | 吉翁号 | Beam_Fire_1_Pink / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 旧弹道或旧特效 | 有线浮游炮 [ZN_MS_06Z_HandFunnel](../data/library/weapons/ZN_MS_06Z_HandFunnel/weapon.json) | 塞可缪搭载实验型扎古 | Beam_Fire_1_Pink / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 旧开火 | 肩部加农炮 [Common_Cannon_FA_78_1B](../data/library/weapons/Common_Cannon_FA_78_1B/weapon.json) | 全装甲高达B型 | GBO2_FA_78_1B_BZ_Fire_1 / Explosion_Hit_1_L | 榴弹炮 → 榴弹炮 → 榴弹炮 |
| 旧开火 | 手雷 [Common_Grenade_B](../data/library/weapons/Common_Grenade_B/weapon.json) | 吉姆突击型、吉姆突击轻装甲型、吉姆突击型[宇宙式样]、吉姆夜巡者II、吉姆 斯巴达、吉姆狙击型II、吉姆夜巡者 | Cqb_Fire_2_White_R_S / Explosion_Hit_1 | 无 → 手榴弹 → 加农炮 |
| 旧开火 | 燃烧手雷 [Common_Grenade_B_Burned](../data/library/weapons/Common_Grenade_B_Burned/weapon.json) | 钢加农II | Cqb_Fire_2_White_R_S / Burned_Hit_1 | 无 → 手榴弹 → 加农炮 |
| 旧开火 | 手雷 [Common_Grenade_D](../data/library/weapons/Common_Grenade_D/weapon.json) | 扎古II改[指挥官式样] | Cqb_Fire_2_White_R_S / Explosion_Hit_1 | 无 → 手榴弹 → 加农炮 |
| 旧开火 | 肩部加农炮 [Common_ShellCannon_A](../data/library/weapons/Common_ShellCannon_A/weapon.json) | 吉姆加农［TB］ | Duel_RGC_80_TB_Fire_BZ_1 / Explosion_Hit_1 | 榴弹炮 → 榴弹炮 → 榴弹炮 |
| 旧开火 | 双持100mm机枪 [EF_100mmMG_Double](../data/library/weapons/EF_100mmMG_Double/weapon.json) | 量产型钢加农［WD］ | GBO2_RX_77D_WD_MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 旧开火 | 90mm副机枪 [EF_90mmMG_Sub](../data/library/weapons/EF_90mmMG_Sub/weapon.json) | 吉姆狙击型II［WD］ | GBO2_RGM_79SP2_WD_MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 旧开火 | 90mm机枪 [EF_90mmMG_TB](../data/library/weapons/EF_90mmMG_TB/weapon.json) | 陆战型吉姆改［TB］ | Duel_RGM_79C_G__TB_Fire_MG,Duel_RGM_79C_G__TB_Fire_BZ_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 旧开火 | 光束喷枪 [EF_BeamSprayGunB2](../data/library/weapons/EF_BeamSprayGunB2/weapon.json) | 吉姆加农［TB］、吉姆改、吉姆改[宇宙配色] | Duel_RGC_80_TB_Fire_BR / Beam_Hit_1_S_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 旧开火 | 三联装光束步枪 [EF_FA_78_1B_BR](../data/library/weapons/EF_FA_78_1B_BR/weapon.json) | 全装甲高达B型 | GBO2_FA_78_1B_Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 旧开火 | 背部导弹发射器 [EF_FA_78_1B_LMS](../data/library/weapons/EF_FA_78_1B_LMS/weapon.json) | 全装甲高达B型 | GBO2_FA_78_1B_BZ_Fire_1 / Explosion_Hit_1_L | 导弹 → 导弹 → 导弹 |
| 旧开火 | 大型导弹 [EF_FA_78_1B_MS](../data/library/weapons/EF_FA_78_1B_MS/weapon.json) | 全装甲高达B型 | GBO2_FA_78_1B_BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 旧开火 | 机体导弹齐射 [EF_FA_78_1B_MoveShoot](../data/library/weapons/EF_FA_78_1B_MoveShoot/weapon.json) | 全装甲高达B型 | GBO2_FA_78_1B_BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 旧开火 | 双管光束步枪 [EF_FA_78_1_BR](../data/library/weapons/EF_FA_78_1_BR/weapon.json) | 全装甲高达艾历克斯、全装甲高达、全装甲高达［去甲］ | Duel_FA_78NT_1_Fire_BR / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 旧开火 | 手榴弹 [EF_Grenade_A](../data/library/weapons/EF_Grenade_A/weapon.json) | 吉姆狙击型II［WD］ | Cqb_Fire_2_White_R_S / Explosion_Hit_1_L | 无 → 手榴弹 → 加农炮 |
| 旧开火 | 光束狙击枪 [EF_LongRangeBeamSniperRifle_WD](../data/library/weapons/EF_LongRangeBeamSniperRifle_WD/weapon.json) | 吉姆狙击型II［WD］ | GBO2_RGM_79SP2_WD_Beam_Fire_1_Pink / Explosion_Hit_1 | 光束 → 光束步枪 → 光束步枪 · Pink |
| 旧开火 | 光束炮 [EF_RX_78GP03D_BeamCannon](../data/library/weapons/EF_RX_78GP03D_BeamCannon/weapon.json) | 高达试作3号机[石斛兰] | Beam_Charge_3_Yellow / Explosion_Hit_1 | 脉冲迸发 → 超大型光束弹 → 电弧崩散 · 黄 |
| 旧开火 | 腕部机枪 [EF_RX_78_NT_1_ArmMG](../data/library/weapons/EF_RX_78_NT_1_ArmMG/weapon.json) | 全装甲高达艾历克斯 | Duel_FA_78NT_1_Fire_MG / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 旧开火 | 磁轨炮 [EF_Railgun_79_D_RG](../data/library/weapons/EF_Railgun_79_D_RG/weapon.json) | 沙漠型吉姆 | Railgun_Fire_1 / Explosion_Hit_2_XS | 加农炮 → 加农炮 → 加农炮 |
| 旧开火 | 舰载光束炮 [GwanzanClass_Turret_BeamCannon](../data/library/weapons/GwanzanClass_Turret_BeamCannon/weapon.json) | 格万赞级 | Beam_Charge_3_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 旧开火 | 胸部光束炮 [ZN_ChestBeamGun](../data/library/weapons/ZN_ChestBeamGun/weapon.json) | 大魔重装型 | Duel_MS_09F_BR_Fire_BR_S_Yellow / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 旧开火 | 光束炮 [ZN_MA_08_BeamCannon](../data/library/weapons/ZN_MA_08_BeamCannon/weapon.json) | 大扎姆、大扎姆[多兹鲁机] | Beam_Charge_3_Yellow / Explosion_Hit_1 | 脉冲迸发 → 超大型光束弹 → 电弧崩散 · 黄 |
| 旧开火 | 机体导弹齐射 [ZN_MS_09F_BR_BodyMS](../data/library/weapons/ZN_MS_09F_BR_BodyMS/weapon.json) | 大魔重装型 | Duel_MS_09F_BR_Fire_BZ_1 / Explosion_Hit_1 | 导弹 → 导弹 → 导弹 |
| 旧开火 | 光束步枪 [ZN_MS_14_A_BR](../data/library/weapons/ZN_MS_14_A_BR/weapon.json) | 勇士［TB］ | Duel_MS_14A_TB_Fire_BR_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 旧开火 | 加特林机枪 [ZN_Minigun](../data/library/weapons/ZN_Minigun/weapon.json) | 大魔重装型 | Duel_MS_09F_BR_Fire_MG / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 旧命中 | 闪光弹 [Common_EyeFlash](../data/library/weapons/Common_EyeFlash/weapon.json) | 阿格盖 | MG_Fire_1 / Flash_Hit_1_L | 小口径 → 机枪 → 机枪 |
| 旧命中 | 重型MEGA光束炮 [EF_HFA_78_3_MegaBeamCannon](../data/library/weapons/EF_HFA_78_3_MegaBeamCannon/weapon.json) | 重型全装甲7号机 | Beam_Fire_1_Pink / Explosion_Hit_1 | 重光束 → 重光束 → 重光束 · Pink |
| 旧命中 | 光束炮 [ZN_AMX_002_BeamCannon](../data/library/weapons/ZN_AMX_002_BeamCannon/weapon.json) | 路维·捷露 | Beam_Fire_1_Yellow / Explosion_Hit_1 | 脉冲迸发 → 超大型光束弹 → 电弧崩散 · 黄 |
| 旧命中 | 海蛇电击器 [ZN_MA_06_Leader](../data/library/weapons/ZN_MA_06_Leader/weapon.json) | 瓦尔·瓦罗 | MG_Fire_1 / Flash_1_N | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 对空机枪 [AlbionClass_Turret_AA](../data/library/weapons/AlbionClass_Turret_AA/weapon.json) | 阿鲁比昂 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [AlbionClass_Turret_AMS](../data/library/weapons/AlbionClass_Turret_AMS/weapon.json) | 阿鲁比昂 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载光束炮 [AlbionClass_Turret_BeamCannon](../data/library/weapons/AlbionClass_Turret_BeamCannon/weapon.json) | 阿鲁比昂 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 舰载光束炮 [AlbionClass_Turret_MegaBeamCannon](../data/library/weapons/AlbionClass_Turret_MegaBeamCannon/weapon.json) | 阿鲁比昂 | Beam_Charge_3_Pink / Beam_Exp_1_Pink | 重光束 → 重光束 → 重光束 · Pink |
| 同一枪口多次闪光 | 对空机枪 [BirminghamClass_Turret_AA](../data/library/weapons/BirminghamClass_Turret_AA/weapon.json) | 伯明翰级 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [BirminghamClass_Turret_AMS](../data/library/weapons/BirminghamClass_Turret_AMS/weapon.json) | 伯明翰级 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载光束炮 [BirminghamClass_Turret_BeamCannon](../data/library/weapons/BirminghamClass_Turret_BeamCannon/weapon.json) | 伯明翰级 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 舰载导弹发射器 [BirminghamClass_Turret_MS](../data/library/weapons/BirminghamClass_Turret_MS/weapon.json) | 伯明翰级 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 对空机枪 [ChivvayClassKai_Turret_AA](../data/library/weapons/ChivvayClassKai_Turret_AA/weapon.json) | 契贝级改 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [ChivvayClassKai_Turret_AMS](../data/library/weapons/ChivvayClassKai_Turret_AMS/weapon.json) | 契贝级改 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载光束炮 [ChivvayClassKai_Turret_BeamCannon](../data/library/weapons/ChivvayClassKai_Turret_BeamCannon/weapon.json) | 契贝级改 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 同一枪口多次闪光 | 舰载机枪 [ChivvayClassKai_Turret_MG](../data/library/weapons/ChivvayClassKai_Turret_MG/weapon.json) | 契贝级改 | MG_Fire_1_S / MG_Hit_1 | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 舰载导弹发射器 [ChivvayClassKai_Turret_MS](../data/library/weapons/ChivvayClassKai_Turret_MS/weapon.json) | 契贝级改 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 对空机枪 [ColumbusClassKai_Turret_AA](../data/library/weapons/ColumbusClassKai_Turret_AA/weapon.json) | 哥伦布级改 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 加农炮 [Common_DoubleCannon_NoStop](../data/library/weapons/Common_DoubleCannon_NoStop/weapon.json) | 高达6号机 | BZ_Fire_1 / Explosion_Hit_1_L | 榴弹炮 → 榴弹炮 → 榴弹炮 |
| 同一枪口多次闪光 | 双重导弹发射器 [Common_DoubleMS_PublicClass](../data/library/weapons/Common_DoubleMS_PublicClass/weapon.json) | 共和国级 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 迫击炮轰炸 [Common_MortarDouble_Bombing_Shell](../data/library/weapons/Common_MortarDouble_Bombing_Shell/weapon.json) | 玖阿格、量产型钢加农 | BZ_Fire_1 / Explosion_Hit_1 | 榴弹炮 → 抛射烟迹 → 榴弹炮 |
| 同一枪口多次闪光 | 导弹发射器 [EF_FA_78_1_MS](../data/library/weapons/EF_FA_78_1_MS/weapon.json) | 全装甲高达 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 导弹发射器 [EF_FA_78_3_MS](../data/library/weapons/EF_FA_78_3_MS/weapon.json) | 全装甲高达七号机 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 光束步枪 [EF_FA_78_G_BR](../data/library/weapons/EF_FA_78_G_BR/weapon.json) | 全装甲高达陆战型 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 光束步枪 [EF_FF_X_II_BR](../data/library/weapons/EF_FF_X_II_BR/weapon.json) | 核心战斗机II、核心战斗机II[FB]、核心战斗机II[GP00] | Beam_Fire_1_Pink_S / Beam_Hit_1_S_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 双联光束炮 [EF_HFA_78_3_BeamCannon_Double](../data/library/weapons/EF_HFA_78_3_BeamCannon_Double/weapon.json) | 重型全装甲7号机 | Beam_Fire_1_Pink / Beam_Exp_1_Pink | 重光束 → 重光束 → 重光束 · Pink |
| 同一枪口多次闪光 | 机体导弹发射器 [EF_HFA_78_3_BodyMS](../data/library/weapons/EF_HFA_78_3_BodyMS/weapon.json) | 重型全装甲7号机 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 双持超级火箭筒 [EF_HypeBazooka_Double](../data/library/weapons/EF_HypeBazooka_Double/weapon.json) | G-3高达 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 同一枪口多次闪光 | 双持折叠火箭筒 [EF_HypeBazooka_GP03S_Double](../data/library/weapons/EF_HypeBazooka_GP03S_Double/weapon.json) | 高达试作3号机[石斛兰]、高达试作3号机 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 同一枪口多次闪光 | 加特林机枪 [EF_Minigun](../data/library/weapons/EF_Minigun/weapon.json) | 高达5号机[Bst]、苍白骑士[宇宙战规格]、苍白骑士[宇宙战规格] [HADES] | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 导弹发射器 [EF_RAG_79_G1_MS](../data/library/weapons/EF_RAG_79_G1_MS/weapon.json) | 水中型高达 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 导弹发射器 [EF_RAG_79_MS](../data/library/weapons/EF_RAG_79_MS/weapon.json) | 水中型吉姆 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 肩部导弹 [EF_RAG_79_ShoulderMS](../data/library/weapons/EF_RAG_79_ShoulderMS/weapon.json) | 高达试作1号机[水中型] | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 双联光束加农炮 [EF_RGC_83_DoubleBeamCannon](../data/library/weapons/EF_RGC_83_DoubleBeamCannon/weapon.json) | 吉姆加农II、吉莱完全特装型 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 盾牌机枪 [EF_RGM_79HC_ShieldMG](../data/library/weapons/EF_RGM_79HC_ShieldMG/weapon.json) | 吉姆防御特装型 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 导弹发射器 [EF_RGM_79S_MS_Line](../data/library/weapons/EF_RGM_79S_MS_Line/weapon.json) | 吉姆 斯巴达 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 大型多联装火箭弹 [EF_RX_78GP02A_MRLS_L](../data/library/weapons/EF_RX_78GP02A_MRLS_L/weapon.json) | 高达试作2号机 | BZ_Fire_1_S / Explosion_Hit_1 | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 左侧大型多联装火箭弹 [EF_RX_78GP02A_MRLS_L_L](../data/library/weapons/EF_RX_78GP02A_MRLS_L_L/weapon.json) | 高达试作2号机 | BZ_Fire_1_S / Explosion_Hit_1 | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 小型多联装火箭弹 [EF_RX_78GP02A_MRLS_S](../data/library/weapons/EF_RX_78GP02A_MRLS_S/weapon.json) | 高达试作2号机 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 碎击炮 [EF_RX_81_GG](../data/library/weapons/EF_RX_81_GG/weapon.json) | GLine 轻装甲型 Super Ultra Plus、吉莱标准装甲型 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 导弹发射器 [EF_RX_81_MS](../data/library/weapons/EF_RX_81_MS/weapon.json) | 吉莱轻装甲型、GLine 轻装甲型 Super Ultra Plus | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 对空机枪 [GrayPhantomClass_Turret_AA](../data/library/weapons/GrayPhantomClass_Turret_AA/weapon.json) | 灰色幽灵级 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [GrayPhantomClass_Turret_AMS](../data/library/weapons/GrayPhantomClass_Turret_AMS/weapon.json) | 灰色幽灵级 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载加农炮 [GrayPhantomClass_Turret_Cannon](../data/library/weapons/GrayPhantomClass_Turret_Cannon/weapon.json) | 灰色幽灵级 | BZ_Fire_1 / Explosion_Hit_1_L | 加农炮 → 加农炮 → 加农炮 |
| 同一枪口多次闪光 | 舰载光束炮 [GrayPhantomClass_Turret_MegaBeamCannon](../data/library/weapons/GrayPhantomClass_Turret_MegaBeamCannon/weapon.json) | 灰色幽灵级 | Beam_Charge_3_Pink / Beam_Exp_1_Pink | 重光束 → 重光束 → 重光束 · Pink |
| 同一枪口多次闪光 | 对空机枪 [MagellanClassKai_Turret_AA](../data/library/weapons/MagellanClassKai_Turret_AA/weapon.json) | 麦哲伦级改 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [MagellanClassKai_Turret_AMS](../data/library/weapons/MagellanClassKai_Turret_AMS/weapon.json) | 麦哲伦级改 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载光束炮 [MagellanClassKai_Turret_BeamCannon](../data/library/weapons/MagellanClassKai_Turret_BeamCannon/weapon.json) | 麦哲伦级改 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 对空机枪 [MagellanClassLateType_Turret_AA](../data/library/weapons/MagellanClassLateType_Turret_AA/weapon.json) | 麦哲伦级后期型 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [MagellanClassLateType_Turret_AMS](../data/library/weapons/MagellanClassLateType_Turret_AMS/weapon.json) | 麦哲伦级后期型 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载光束炮 [MagellanClassLateType_Turret_BeamCannon](../data/library/weapons/MagellanClassLateType_Turret_BeamCannon/weapon.json) | 麦哲伦级后期型 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 对空机枪 [MusaiClassLateType_0083_Turret_AA](../data/library/weapons/MusaiClassLateType_0083_Turret_AA/weapon.json) | 姆塞级后期型[0083] | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 舰载光束炮 [MusaiClassLateType_0083_Turret_BeamCannon](../data/library/weapons/MusaiClassLateType_0083_Turret_BeamCannon/weapon.json) | 姆塞级后期型[0083] | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 同一枪口多次闪光 | 舰载导弹发射器 [MusaiClassLateType_0083_Turret_MS](../data/library/weapons/MusaiClassLateType_0083_Turret_MS/weapon.json) | 姆塞级后期型[0083] | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 对空机枪 [MusaiClassLateType_Turret_AA](../data/library/weapons/MusaiClassLateType_Turret_AA/weapon.json) | 姆塞级后期型 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 舰载光束炮 [MusaiClassLateType_Turret_BeamCannon](../data/library/weapons/MusaiClassLateType_Turret_BeamCannon/weapon.json) | 姆塞级后期型 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 同一枪口多次闪光 | 舰载导弹发射器 [MusaiClassLateType_Turret_MS](../data/library/weapons/MusaiClassLateType_Turret_MS/weapon.json) | 姆塞级后期型 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 对空机枪 [PazockClass_Turret_AA](../data/library/weapons/PazockClass_Turret_AA/weapon.json) | 帕佐克级 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 对空机枪 [SalamisClassKai_Turret_AA](../data/library/weapons/SalamisClassKai_Turret_AA/weapon.json) | 萨拉米斯级改 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [SalamisClassKai_Turret_AMS](../data/library/weapons/SalamisClassKai_Turret_AMS/weapon.json) | 萨拉米斯级改 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载光束炮 [SalamisClassKai_Turret_BeamCannon](../data/library/weapons/SalamisClassKai_Turret_BeamCannon/weapon.json) | 萨拉米斯级改 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 舰载机枪 [SalamisClassKai_Turret_MG](../data/library/weapons/SalamisClassKai_Turret_MG/weapon.json) | 萨拉米斯级改 | MG_Fire_1_S / MG_Hit_1 | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 舰载导弹发射器 [SalamisClassKai_Turret_MS](../data/library/weapons/SalamisClassKai_Turret_MS/weapon.json) | 萨拉米斯级改 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 对空机枪 [SalamisClassLateType_Turret_AA](../data/library/weapons/SalamisClassLateType_Turret_AA/weapon.json) | 萨拉米斯级后期型 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [SalamisClassLateType_Turret_AMS](../data/library/weapons/SalamisClassLateType_Turret_AMS/weapon.json) | 萨拉米斯级后期型 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载光束炮 [SalamisClassLateType_Turret_BeamCannon](../data/library/weapons/SalamisClassLateType_Turret_BeamCannon/weapon.json) | 萨拉米斯级后期型 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 同一枪口多次闪光 | 舰载机枪 [SalamisClassLateType_Turret_MG](../data/library/weapons/SalamisClassLateType_Turret_MG/weapon.json) | 萨拉米斯级后期型 | MG_Fire_1_S / MG_Hit_1 | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 舰载导弹发射器 [SalamisClassLateType_Turret_MS](../data/library/weapons/SalamisClassLateType_Turret_MS/weapon.json) | 萨拉米斯级后期型 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 双持360mm火箭筒改 [ZN_360mmBazookaKai_Double](../data/library/weapons/ZN_360mmBazookaKai_Double/weapon.json) | 斗士、斗士原型机 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 同一枪口多次闪光 | 反舰导弹 [ZN_AMX_002_AntiShipMS](../data/library/weapons/ZN_AMX_002_AntiShipMS/weapon.json) | 路维·捷露 | BZ_Fire_1_S / Explosion_Hit_1 | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 导弹发射器 [ZN_AMX_002_MS](../data/library/weapons/ZN_AMX_002_MS/weapon.json) | 路维·捷露 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 对空导弹 [ZN_MAM_07_AMS](../data/library/weapons/ZN_MAM_07_AMS/weapon.json) | 格拉布罗 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 导弹发射器 [ZN_MAM_07_MS](../data/library/weapons/ZN_MAM_07_MS/weapon.json) | 格拉布罗 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 光束炮 [ZN_MAN_03_BG_1](../data/library/weapons/ZN_MAN_03_BG_1/weapon.json) | 布劳布罗 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 同一枪口多次闪光 | 光束炮 [ZN_MAN_03_BG_2](../data/library/weapons/ZN_MAN_03_BG_2/weapon.json) | 布劳布罗 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 同一枪口多次闪光 | 光束炮 [ZN_MAN_03_BG_3](../data/library/weapons/ZN_MAN_03_BG_3/weapon.json) | 布劳布罗 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 同一枪口多次闪光 | 光束炮 [ZN_MAN_08_BeamCannon](../data/library/weapons/ZN_MAN_08_BeamCannon/weapon.json) | 艾尔美斯 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 同一枪口多次闪光 | 导弹发射器 [ZN_MA_05_MS](../data/library/weapons/ZN_MA_05_MS/weapon.json) | 比格罗 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 光束步枪 [ZN_MA_06_BR](../data/library/weapons/ZN_MA_06_BR/weapon.json) | 瓦尔·瓦罗 | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 同一枪口多次闪光 | 导弹发射器 [ZN_MA_06_MS](../data/library/weapons/ZN_MA_06_MS/weapon.json) | 瓦尔·瓦罗 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 机枪 [ZN_MSM_03C_MG](../data/library/weapons/ZN_MSM_03C_MG/weapon.json) | 高战蟹 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 导弹发射器 [ZN_MSM_04G_HG](../data/library/weapons/ZN_MSM_04G_HG/weapon.json) | 玖阿格 | BZ_Fire_1 / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 导弹发射器 [ZN_MSM_08_MS](../data/library/weapons/ZN_MSM_08_MS/weapon.json) | 佐寇克 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 胸部米加粒子炮 [ZN_MSM_10_ChestBeam](../data/library/weapons/ZN_MSM_10_ChestBeam/weapon.json) | 索克 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 同一枪口多次闪光 | 光束炮 [ZN_MSN_01_BG](../data/library/weapons/ZN_MSN_01_BG/weapon.json) | 高机动型塞可缪搭载实验型扎古 | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 同一枪口多次闪光 | 光束炮 [ZN_MSN_02_BG](../data/library/weapons/ZN_MSN_02_BG/weapon.json) | 吉翁号 | Beam_Fire_1_Yellow_S / Beam_Hit_2_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 同一枪口多次闪光 | 光束炮 [ZN_MSN_02_BeamCannon](../data/library/weapons/ZN_MSN_02_BeamCannon/weapon.json) | 吉翁号 | Beam_Charge_3_Yellow / Beam_Exp_1_Yellow | 重光束 → 重光束 → 重光束 · Yellow |
| 同一枪口多次闪光 | 光束炮 [ZN_MS_06Z_BG](../data/library/weapons/ZN_MS_06Z_BG/weapon.json) | 塞可缪搭载实验型扎古 | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 同一枪口多次闪光 | 盾牌火箭弹 [ZN_MS_15B_ShieldRocket](../data/library/weapons/ZN_MS_15B_ShieldRocket/weapon.json) | 强人高机动型、强人海军陆战队型、强人海军陆战队型[指挥官]、强人克里格 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 双联甲拳弹 [ZN_Panzerfaust_Double](../data/library/weapons/ZN_Panzerfaust_Double/weapon.json) | 斗士 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 同一枪口多次闪光 | 盾牌针刺导弹 [ZN_YMS_15_ShieldMS](../data/library/weapons/ZN_YMS_15_ShieldMS/weapon.json) | 量产型强人、加里波第α高机动型、强人、强人艾欧斯、强人[马克贝机] | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 对空机枪 [ZanzibarClassKai_0083_Turret_AA](../data/library/weapons/ZanzibarClassKai_0083_Turret_AA/weapon.json) | 桑吉巴尔级改[0083] | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [ZanzibarClassKai_0083_Turret_AMS](../data/library/weapons/ZanzibarClassKai_0083_Turret_AMS/weapon.json) | 桑吉巴尔级改[0083] | BZ_Fire_1_S / Explosion_Hit_1 | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载机枪 [ZanzibarClassKai_0083_Turret_MG](../data/library/weapons/ZanzibarClassKai_0083_Turret_MG/weapon.json) | 桑吉巴尔级改[0083] | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 舰载光束炮 [ZanzibarClassKai_0083_Turret_MegaBeamCannon](../data/library/weapons/ZanzibarClassKai_0083_Turret_MegaBeamCannon/weapon.json) | 桑吉巴尔级改[0083] | Beam_Charge_3_Yellow / Beam_Exp_1_Yellow | 重光束 → 重光束 → 重光束 · Yellow |
| 同一枪口多次闪光 | 对空机枪 [ZanzibarClassKai_Turret_AA](../data/library/weapons/ZanzibarClassKai_Turret_AA/weapon.json) | 桑吉巴尔级改 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 同一枪口多次闪光 | 反MS导弹 [ZanzibarClassKai_Turret_AMS](../data/library/weapons/ZanzibarClassKai_Turret_AMS/weapon.json) | 桑吉巴尔级改 | BZ_Fire_1_S / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 同一枪口多次闪光 | 舰载加农炮 [ZanzibarClassKai_Turret_Cannon](../data/library/weapons/ZanzibarClassKai_Turret_Cannon/weapon.json) | 桑吉巴尔级改 | BZ_Fire_1 / Explosion_Hit_1_L | 加农炮 → 加农炮 → 加农炮 |
| 同一枪口多次闪光 | 舰载光束炮 [ZanzibarClassKai_Turret_MegaBeamCannon](../data/library/weapons/ZanzibarClassKai_Turret_MegaBeamCannon/weapon.json) | 桑吉巴尔级改 | Beam_Charge_3_Yellow / Beam_Exp_1_Yellow | 重光束 → 重光束 → 重光束 · Yellow |
| 依赖旧名称匹配 | 腕部机枪 [Common_ArmMG](../data/library/weapons/Common_ArmMG/weapon.json) | 大丁草-4、勇士海军陆战队型、勇士海军陆战队型[指挥官型]、勇士［VD］、勇士J型、勇士J型[松永真专用机]、强人高机动型、强人海军陆战队型、强人海军陆战队型[指挥官]、高达NT-1［全装甲］ | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 单发肩部加农炮 · 停步 · 右 · LV1 [Common_Cannon](../data/library/weapons/Common_Cannon/weapon.json) | 全装甲高达、全装甲高达陆战型、大魔加农一型、吉姆加农、吉姆加农[空间战式样]、吉姆加农［WD］、吉莱突击装甲型 | BZ_Fire_1 / Explosion_Hit_1_S | 榴弹炮 → 榴弹炮 → 榴弹炮 |
| 依赖旧名称匹配 | 双重肩部加农炮 [Common_DoubleCannon](../data/library/weapons/Common_DoubleCannon/weapon.json) | 大魔加农二型、强人加农型、量产型钢加农 | BZ_Fire_1 / Explosion_Hit_1_S | 榴弹炮 → 榴弹炮 → 榴弹炮 |
| 依赖旧名称匹配 | 火神炮 [Common_DoubleVulcan_MA_08](../data/library/weapons/Common_DoubleVulcan_MA_08/weapon.json) | 大扎姆、大扎姆[多兹鲁机] | MG_Fire_1 / MG_Hit_1 | 小口径 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 头部火神炮 [Common_DoubleVulcan_MS](../data/library/weapons/Common_DoubleVulcan_MS/weapon.json) | 大丁草-4、全装甲高达、全装甲高达［去甲］、重高达、全装甲高达七号机、全装甲高达陆战型、多瓦吉、勇士J型、勇士J型[松永真专用机]、斗士、吉姆加农II、吉姆改、吉姆改[宇宙配色]、吉姆寒冷地带式样、吉姆突击型、吉姆突击轻装甲型、吉姆突击型[宇宙式样]、吉姆特装型、吉姆大功率型、量产型钢加农、钢加农II、高达试作0号机、高达试作1号机、高达试作1号机[FB]、高达试作2号机、高达试作3号机、高达试作4号机、高达NT-1、高达NT-1［全装甲］、枪手高达、G-3高达、高达4号机[Bst]、高达5号机[Bst]、高达6号机、高达7号机、苍白骑兵 [HADES]、苍白骑士[宇宙战规格]、苍白骑士[宇宙战规格] [HADES]、吉莱、吉莱突击装甲型、吉莱完全特装型、吉莱轻装甲型、GLine 轻装甲型 Super Ultra Plus、吉莱标准装甲型、扎梅尔、斗士原型机 | MG_Fire_1 / MG_Hit_1 | 小口径 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 火神炮 [Common_DoubleVulcan_MS_MSM_04N](../data/library/weapons/Common_DoubleVulcan_MS_MSM_04N/weapon.json) | 阿格盖 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 火神炮 [Common_DoubleVulcan_RGM_79HC](../data/library/weapons/Common_DoubleVulcan_RGM_79HC/weapon.json) | 吉姆防御特装型 | MG_Fire_1_S / MG_Hit_1_S | 小口径 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 腕部导弹 [Common_HandMS](../data/library/weapons/Common_HandMS/weapon.json) | 勇士加农 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 左腕导弹 [Common_HandMS_L](../data/library/weapons/Common_HandMS_L/weapon.json) | 大魔加农二型 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 单发迫击炮轰炸 [Common_Mortar](../data/library/weapons/Common_Mortar/weapon.json) | 大魔加农一型、吉姆加农 | Mortar_Subdued_BZ_Fire_1 / Mortar_Subdued_Explosion_Hit_1_XL | 榴弹炮 → 抛射烟迹 → 榴弹炮 |
| 依赖旧名称匹配 | 双重迫击炮轰炸 [Common_MortarDouble](../data/library/weapons/Common_MortarDouble/weapon.json) | 大魔加农二型、强人加农型 | Mortar_Subdued_BZ_Fire_1 / Mortar_Subdued_Explosion_Hit_1_XL | 榴弹炮 → 抛射烟迹 → 榴弹炮 |
| 依赖旧名称匹配 | 迫击炮轰炸 [Common_Mortar_Bombing_Shell](../data/library/weapons/Common_Mortar_Bombing_Shell/weapon.json) | 吉姆加农[空间战式样] | BZ_Fire_1 / Explosion_Hit_1 | 榴弹炮 → 抛射烟迹 → 榴弹炮 |
| 依赖旧名称匹配 | 迫击炮轰炸 [Common_Mortar_YMS_16M](../data/library/weapons/Common_Mortar_YMS_16M/weapon.json) | 扎梅尔 | BZ_Fire_1 / Explosion_Hit_1_XL | 榴弹炮 → 抛射烟迹 → 榴弹炮 |
| 依赖旧名称匹配 | 100mm机枪 [EF_100mmMG](../data/library/weapons/EF_100mmMG/weapon.json) | 吉姆加农［WD］、装甲强化型吉姆、吉姆打击型、钢加农II | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 狙击步枪 [EF_75mmSniperRifle](../data/library/weapons/EF_75mmSniperRifle/weapon.json) | 吉姆狙击型II | BZ_Fire_1_S / Explosion_Hit_2_XS | 加农炮 → 加农炮 → 加农炮 |
| 依赖旧名称匹配 | 90mm机枪前期型 [EF_90mmMG](../data/library/weapons/EF_90mmMG/weapon.json) | 吉姆加农、吉姆改、吉姆改[宇宙配色]、吉姆突击型、吉姆突击轻装甲型、吉姆突击型[宇宙式样]、吉姆防御特装型、吉姆夜巡者II、吉姆大功率型、吉姆狙击型II、吉姆夜巡者、量产型钢加农、苍白骑士[宇宙战规格]、苍白骑士[宇宙战规格] [HADES] | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 90mm机枪 [EF_90mmMG_79D](../data/library/weapons/EF_90mmMG_79D/weapon.json) | 吉姆寒冷地带式样 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 90mm机枪 [EF_90mmMG_L](../data/library/weapons/EF_90mmMG_L/weapon.json) | 高达试作1号机 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 水中用导弹发射器 [EF_AquaMissileLauncher](../data/library/weapons/EF_AquaMissileLauncher/weapon.json) | 水中型吉姆、水中型高达、高达试作1号机[水中型] | BZ_Fire_1 / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | BOWA光束枪 [EF_BOWA_BeamGun](../data/library/weapons/EF_BOWA_BeamGun/weapon.json) | 吉姆夜巡者II、吉姆夜巡者 | Beam_Fire_1_Pink_S / Beam_Hit_1_S_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 依赖旧名称匹配 | 火箭筒 [EF_BalzacBazooka](../data/library/weapons/EF_BalzacBazooka/weapon.json) | 吉姆加农[空间战式样] | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 光束枪 [EF_BeamGun](../data/library/weapons/EF_BeamGun/weapon.json) | 吉姆突击型、吉姆突击轻装甲型、吉姆突击型[宇宙式样]、高达试作0号机 | Beam_Fire_1_Pink / Beam_Hit_1_S_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_BeamRifleAuqa](../data/library/weapons/EF_BeamRifleAuqa/weapon.json) | 水中型高达 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束喷枪 [EF_BeamSprayGun](../data/library/weapons/EF_BeamSprayGun/weapon.json) | 吉姆加农、吉姆加农[空间战式样]、吉姆狙击特装型 | Beam_Fire_1_Pink / Beam_Hit_1_S_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 依赖旧名称匹配 | 光束霰弹枪 [EF_BeamSprayGunE2](../data/library/weapons/EF_BeamSprayGunE2/weapon.json) | 吉姆防御特装型 | Beam_Fire_1_Pink_S / Beam_Hit_1_S_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 依赖旧名称匹配 | 光束霰弹枪 [EF_BeamSprayGunFD](../data/library/weapons/EF_BeamSprayGunFD/weapon.json) | 装甲强化型吉姆、沙漠型吉姆 | Beam_Fire_1_Pink_S / Beam_Hit_1_S_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 依赖旧名称匹配 | 光束炮 [EF_FA_78_2_BeamCannon](../data/library/weapons/EF_FA_78_2_BeamCannon/weapon.json) | 重高达 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 机枪 [EF_FA_78_2_FrameLauncher_MG](../data/library/weapons/EF_FA_78_2_FrameLauncher_MG/weapon.json) | 重高达 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 导弹发射器 [EF_FA_78_G_MS](../data/library/weapons/EF_FA_78_G_MS/weapon.json) | 全装甲高达陆战型 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 重光束步枪 [EF_GLine_HBR](../data/library/weapons/EF_GLine_HBR/weapon.json) | 吉莱轻装甲型、GLine 轻装甲型 Super Ultra Plus | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_GLine_SBR](../data/library/weapons/EF_GLine_SBR/weapon.json) | 吉莱、吉莱完全特装型、吉莱轻装甲型、吉莱标准装甲型 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 90mm机枪 [EF_GMRifle](../data/library/weapons/EF_GMRifle/weapon.json) | 吉姆加农II、吉姆特装型、吉姆大功率型 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 导弹货柜 [EF_GP_03D_MSL_AMS](../data/library/weapons/EF_GP_03D_MSL_AMS/weapon.json) | 高达试作3号机[石斛兰] | BZ_Fire_1 / Explosion_Hit_1 | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 陆战型火箭筒前期型 [EF_GroundTypeBazooka](../data/library/weapons/EF_GroundTypeBazooka/weapon.json) | 苍白骑士[宇宙战规格]、苍白骑士[宇宙战规格] [HADES] | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 陆战型导弹发射器 [EF_GroundTypeMissileLauncher](../data/library/weapons/EF_GroundTypeMissileLauncher/weapon.json) | 陆战型吉姆改［TB］ | BZ_Fire_1 / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 鱼叉枪 [EF_HarpoonGun](../data/library/weapons/EF_HarpoonGun/weapon.json) | 水中型吉姆 | BZ_Fire_1 / Explosion_Hit_1_XS | 导弹 → 加农炮 → 加农炮 |
| 依赖旧名称匹配 | 超级火箭筒前期型 [EF_HypeBazooka](../data/library/weapons/EF_HypeBazooka/weapon.json) | 吉姆寒冷地带式样、装甲强化型吉姆、吉姆打击型、吉姆突击型、吉姆突击轻装甲型、吉姆突击型[宇宙式样]、吉姆防御特装型、吉姆夜巡者II、吉姆狙击特装型、吉姆狙击型II、高达4号机[Bst]、高达5号机[Bst]、吉莱 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 火箭筒 [EF_HypeBazookaKai](../data/library/weapons/EF_HypeBazookaKai/weapon.json) | 吉姆改、吉姆改[宇宙配色]、吉姆特装型、吉姆大功率型、高达试作1号机、高达试作1号机[FB]、吉莱标准装甲型 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | NT-1 专用火箭筒 [EF_HypeBazooka_NT_1](../data/library/weapons/EF_HypeBazooka_NT_1/weapon.json) | 高达NT-1、高达NT-1［全装甲］ | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 光束步枪 [EF_HyperBeamRifle](../data/library/weapons/EF_HyperBeamRifle/weapon.json) | 高达4号机[Bst]、高达5号机[Bst]、苍白骑兵 [HADES]、苍白骑士[宇宙战规格]、苍白骑士[宇宙战规格] [HADES] | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 长距离步枪 [EF_LongRifle](../data/library/weapons/EF_LongRifle/weapon.json) | 吉姆改、吉姆改[宇宙配色] | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 腕部90mm机枪 [EF_NT_1_ArmMG](../data/library/weapons/EF_NT_1_ArmMG/weapon.json) | 高达NT-1 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | EF PublicClass AntiShipMS [EF_PublicClass_AntiShipMS](../data/library/weapons/EF_PublicClass_AntiShipMS/weapon.json) | 共和国级 | BZ_Fire_1_S / Explosion_Hit_1 | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 光束狙击枪 [EF_R4_BeamSniperRifle](../data/library/weapons/EF_R4_BeamSniperRifle/weapon.json) | 吉姆狙击特装型、吉姆狙击型II | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 鱼叉枪 [EF_RAG_79_G1_HG](../data/library/weapons/EF_RAG_79_G1_HG/weapon.json) | 水中型高达 | BZ_Fire_1 / Explosion_Hit_1_XS | 导弹 → 加农炮 → 加农炮 |
| 依赖旧名称匹配 | 加农炮 [EF_RB_79_LateType_Cannon](../data/library/weapons/EF_RB_79_LateType_Cannon/weapon.json) | 铁球后期型 | BZ_Fire_1 / Explosion_Hit_1_S | 榴弹炮 → 榴弹炮 → 榴弹炮 |
| 依赖旧名称匹配 | 机枪 [EF_RGM_79S_MG](../data/library/weapons/EF_RGM_79S_MG/weapon.json) | 吉姆 斯巴达 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 光束步枪 [EF_RMS_179_BR](../data/library/weapons/EF_RMS_179_BR/weapon.json) | 吉姆加农II、吉姆特装型 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 蓄力光束步枪 [EF_RX_77_2_BR](../data/library/weapons/EF_RX_77_2_BR/weapon.json) | 钢加农II | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束炮 [EF_RX_77_4_BeamCannon](../data/library/weapons/EF_RX_77_4_BeamCannon/weapon.json) | 全装甲高达七号机、钢加农II | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_RX_78GP00_BR](../data/library/weapons/EF_RX_78GP00_BR/weapon.json) | 核心战斗机II[GP00]、高达试作0号机 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_RX_78GP01_BR](../data/library/weapons/EF_RX_78GP01_BR/weapon.json) | 高达试作1号机、高达试作1号机[水中型]、高达试作1号机[FB]、高达试作3号机[石斛兰]、高达试作3号机 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_RX_78GP01_LBR](../data/library/weapons/EF_RX_78GP01_LBR/weapon.json) | 高达试作1号机[FB] | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束火箭筒 [EF_RX_78GP02A_BeamBazooka](../data/library/weapons/EF_RX_78GP02A_BeamBazooka/weapon.json) | 高达试作2号机 | Beam_Fire_1_Yellow / Beam_Exp_1_Yellow | 重光束 → 重光束 → 重光束 · Yellow |
| 依赖旧名称匹配 | 光束步枪 [EF_RX_78GP04G_LBR](../data/library/weapons/EF_RX_78GP04G_LBR/weapon.json) | 高达试作4号机 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | NT-1 专用光束步枪 [EF_RX_78NT_1_BR](../data/library/weapons/EF_RX_78NT_1_BR/weapon.json) | 高达NT-1、高达NT-1［全装甲］ | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_RX_78SP_BR](../data/library/weapons/EF_RX_78SP_BR/weapon.json) | 枪手高达 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_RX_78_3_BR](../data/library/weapons/EF_RX_78_3_BR/weapon.json) | G-3高达 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_RX_78_6_BR](../data/library/weapons/EF_RX_78_6_BR/weapon.json) | 高达6号机 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 光束步枪 [EF_RX_78_7_BR](../data/library/weapons/EF_RX_78_7_BR/weapon.json) | 全装甲高达七号机、重型全装甲7号机、高达7号机 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 复合武装 · 光束步枪 [EF_RX_80_PR_2_FrameLauncher_BR](../data/library/weapons/EF_RX_80_PR_2_FrameLauncher_BR/weapon.json) | 苍白骑兵 [HADES] | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 复合武装 · 机枪 [EF_RX_80_PR_2_FrameLauncher_MG](../data/library/weapons/EF_RX_80_PR_2_FrameLauncher_MG/weapon.json) | 苍白骑兵 [HADES] | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 复合武装 · 导弹 [EF_RX_80_PR_2_FrameLauncher_MS](../data/library/weapons/EF_RX_80_PR_2_FrameLauncher_MS/weapon.json) | 苍白骑兵 [HADES] | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 实弹霰弹枪 [EF_RX_81AS_Shotgun](../data/library/weapons/EF_RX_81AS_Shotgun/weapon.json) | 吉莱突击装甲型 | BZ_Fire_1_S / MG_Hit_1_S | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 磁轨炮附属导弹 [EF_Railgun_79_D_MS](../data/library/weapons/EF_Railgun_79_D_MS/weapon.json) | 沙漠型吉姆 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 105mm机枪 [ZN_105mmMG](../data/library/weapons/ZN_105mmMG/weapon.json) | 大魔加农一型 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 120mm机枪 [TwoHand] [ZN_120mmMG](../data/library/weapons/ZN_120mmMG/weapon.json) | 兹达F、扎古II后期型[EFSF] | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 120mm机枪 [ZN_120mmMGWithGrenadeLauncher](../data/library/weapons/ZN_120mmMGWithGrenadeLauncher/weapon.json) | 扎古II高机动型R-2、扎古II高机动型R-2[强尼专用机]、多瓦吉 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 120mm对空机枪 [ZN_120mmMG_AntiAir](../data/library/weapons/ZN_120mmMG_AntiAir/weapon.json) | 扎古II后期型[EFSF]、扎古II改、大魔加农一型、大魔加农二型 | MG_Fire_1 / Explosion_Hit_1_S | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 120mm机枪 [ZN_120mmMG_L](../data/library/weapons/ZN_120mmMG_L/weapon.json) | 扎古II高机动型R-2[松永真专用机] | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 狙击步枪 [ZN_135mmAntiShipSniper](../data/library/weapons/ZN_135mmAntiShipSniper/weapon.json) | 兹达F | Sniper_Fire_135mm / Explosion_Hit_2_XS | 加农炮 → 加农炮 → 加农炮 |
| 依赖旧名称匹配 | 270mm火箭筒 [ZN_270mmBazooka](../data/library/weapons/ZN_270mmBazooka/weapon.json) | 扎古II改[指挥官式样] | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 270mm火箭筒 [ZN_270mmBazooka_FZ](../data/library/weapons/ZN_270mmBazooka_FZ/weapon.json) | 扎古II改 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 360mm火箭筒 [ZN_360mmBazooka](../data/library/weapons/ZN_360mmBazooka/weapon.json) | 兹达F、扎古II后期型[EFSF]、扎古II高机动型R-2、扎古II高机动型R-2[强尼专用机]、扎古II高机动型R-2[松永真专用机]、大魔F、勇士、勇士陆战型、勇士指挥官型、勇士[夏亚专用机]、加里波第α | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 360mm火箭筒 [ZN_360mmBazookaKai](../data/library/weapons/ZN_360mmBazookaKai/weapon.json) | 力克大魔II、多瓦兹、勇士海军陆战队型、勇士海军陆战队型[指挥官型] | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 360mm火箭筒 [ZN_360mmBazookaShortVer](../data/library/weapons/ZN_360mmBazookaShortVer/weapon.json) | 勇士高机动型、勇士高机动型[强尼专用机]、勇士加农 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 360mm火箭筒 [ZN_360mmBazooka_D](../data/library/weapons/ZN_360mmBazooka_D/weapon.json) | 多瓦吉、大魔高速实验型 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 4X导弹货柜 [ZN_4XMSL](../data/library/weapons/ZN_4XMSL/weapon.json) | 扎古II高机动型R-2、扎古II高机动型R-2[强尼专用机] | BZ_Fire_1 / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 880mm火箭筒 [ZN_880mmBazooka](../data/library/weapons/ZN_880mmBazooka/weapon.json) | 大魔热带型、大魔热带型[0083] | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 光束狙击枪 [ZN_LongRangeBeamSniperRifle](../data/library/weapons/ZN_LongRangeBeamSniperRifle/weapon.json) | 扎古II狙击型 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 依赖旧名称匹配 | 光束炮 [ZN_MA_05_BeamCannon](../data/library/weapons/ZN_MA_05_BeamCannon/weapon.json) | 比格罗 | Beam_Charge_3_Yellow / Beam_Exp_1_Yellow | 重光束 → 重光束 → 重光束 · Yellow |
| 依赖旧名称匹配 | 光束炮 [ZN_MA_06_BeamCannon](../data/library/weapons/ZN_MA_06_BeamCannon/weapon.json) | 瓦尔·瓦罗 | Beam_Charge_3_Yellow / Beam_Exp_1_Yellow | 重光束 → 重光束 → 重光束 · Yellow |
| 依赖旧名称匹配 | 全周光束齐射 [ZN_MA_08_AA_BeamCannon](../data/library/weapons/ZN_MA_08_AA_BeamCannon/weapon.json) | 大扎姆、大扎姆[多兹鲁机] | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 全周预警 → 14 路短照射 → 分段命中 · 黄 |
| 依赖旧名称匹配 | MMP-80机枪前期型 [ZN_MMP80MG](../data/library/weapons/ZN_MMP80MG/weapon.json) | 大魔F、大魔热带型、大魔热带型[0083]、大魔加农二型、勇士、勇士海军陆战队型、勇士指挥官型、勇士[夏亚专用机]、大魔高速实验型 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | MMP-80机枪 [ZN_MMP80MG_FZ](../data/library/weapons/ZN_MMP80MG_FZ/weapon.json) | 扎古II改 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | MMP-80机枪后期型 [ZN_MMP80MG_Kai](../data/library/weapons/ZN_MMP80MG_Kai/weapon.json) | 扎古II改[指挥官式样]、力克大魔II、多瓦兹、勇士高机动型、勇士高机动型[强尼专用机]、勇士加农、勇士陆战型、加里波第α | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 导弹发射器 [ZN_MSM_03C_AMS](../data/library/weapons/ZN_MSM_03C_AMS/weapon.json) | 高战蟹 | BZ_Fire_1 / Explosion_Hit_1 | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 导弹发射器 [ZN_MSM_03C_MS](../data/library/weapons/ZN_MSM_03C_MS/weapon.json) | 高战蟹 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 导弹发射器 [ZN_MSM_07E_MS](../data/library/weapons/ZN_MSM_07E_MS/weapon.json) | 实验型魔蟹 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 光束炮 [ZN_MSM_07_BG](../data/library/weapons/ZN_MSM_07_BG/weapon.json) | 魔蟹、魔蟹[指挥官机]、魔蟹[夏亚专用机] | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 依赖旧名称匹配 | 导弹发射器 [ZN_MSM_07_MS](../data/library/weapons/ZN_MSM_07_MS/weapon.json) | 魔蟹、魔蟹[指挥官机]、魔蟹[夏亚专用机] | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 光束步枪 [ZN_MSN_02_Head_BR](../data/library/weapons/ZN_MSN_02_Head_BR/weapon.json) | 吉翁号[头部] | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 依赖旧名称匹配 | 导弹发射器 [ZN_MS_06D_HandMS](../data/library/weapons/ZN_MS_06D_HandMS/weapon.json) | 大魔加农一型 | BZ_Fire_1 / Explosion_Hit_1_S | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 胸部扩散光束炮 [ZN_MS_09_ChestBeam](../data/library/weapons/ZN_MS_09_ChestBeam/weapon.json) | 大魔F、大魔热带型、大魔热带型[0083]、多瓦吉、力克大魔II、多瓦兹、大魔高速实验型 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 依赖旧名称匹配 | 光束炮 [ZN_MS_14C_BeamCannon](../data/library/weapons/ZN_MS_14C_BeamCannon/weapon.json) | 勇士加农 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 依赖旧名称匹配 | 光束步枪 [ZN_MS_14G_BR](../data/library/weapons/ZN_MS_14G_BR/weapon.json) | 勇士陆战型 | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 依赖旧名称匹配 | 光束步枪 [ZN_MS_14_BR](../data/library/weapons/ZN_MS_14_BR/weapon.json) | 勇士、勇士高机动型、勇士高机动型[强尼专用机]、勇士加农、勇士海军陆战队型、勇士海军陆战队型[指挥官型]、勇士［VD］、勇士指挥官型、勇士[夏亚专用机] | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 依赖旧名称匹配 | 盾牌光束枪 [ZN_MS_15Kg_ShieldBeamGun](../data/library/weapons/ZN_MS_15Kg_ShieldBeamGun/weapon.json) | 强人克里格 | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 依赖旧名称匹配 | 光束步枪 [ZN_MS_17_BR](../data/library/weapons/ZN_MS_17_BR/weapon.json) | 加里波第α | Beam_Fire_1_Yellow / Beam_Hit_2_Yellow | 光束 → 光束步枪 → 光束步枪 · Yellow |
| 依赖旧名称匹配 | 机枪 [ZN_MS_21C_MG](../data/library/weapons/ZN_MS_21C_MG/weapon.json) | 德拉杰 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 铁拳火箭弹 [ZN_Panzerfaust](../data/library/weapons/ZN_Panzerfaust/weapon.json) | 兹达F、佐寇克、扎古II后期型[EFSF]、扎古II改、大魔热带型、大魔热带型[0083]、多瓦吉、勇士海军陆战队型、勇士海军陆战队型[指挥官型]、德拉杰 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 盾装甲拳弹 [ZN_Panzerfaust_Orange](../data/library/weapons/ZN_Panzerfaust_Orange/weapon.json) | 力克大魔II、多瓦兹 | BZ_Fire_1 / Explosion_Hit_1 | 火箭筒 → 火箭筒 → 火箭筒 |
| 依赖旧名称匹配 | 实弹霰弹枪 [ZN_Shotgun](../data/library/weapons/ZN_Shotgun/weapon.json) | 扎古II狙击型 | BZ_Fire_1_S / MG_Hit_1_S | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 实弹霰弹枪 [ZN_ShotgunKai](../data/library/weapons/ZN_ShotgunKai/weapon.json) | 斗士 | BZ_Fire_1_S / MG_Hit_1_S | 机枪 → 机枪 → 机枪 |
| 依赖旧名称匹配 | 光束步枪 [ZN_YMS_15E_Lance_BR](../data/library/weapons/ZN_YMS_15E_Lance_BR/weapon.json) | 强人艾欧斯 | Beam_Fire_1_Pink_S / Beam_Hit_1_S_Pink | 光束 → 光束步枪 → 光束步枪 · Pink |
| 依赖旧名称匹配 | 加农炮 [ZN_YMS_16M_Cannon_AP](../data/library/weapons/ZN_YMS_16M_Cannon_AP/weapon.json) | 扎梅尔 | BZ_Fire_1 / Explosion_Hit_1_S | 加农炮 → 加农炮 → 加农炮 |
| 依赖旧名称匹配 | 加农炮 [ZN_YMS_16M_Cannon_HE](../data/library/weapons/ZN_YMS_16M_Cannon_HE/weapon.json) | 扎梅尔 | BZ_Fire_1 / Explosion_Hit_1 | 榴弹炮 → 榴弹炮 → 榴弹炮 |
| 依赖旧名称匹配 | 导弹发射器 [ZN_YMS_16M_MS](../data/library/weapons/ZN_YMS_16M_MS/weapon.json) | 扎梅尔 | BZ_Fire_1_S / Explosion_Hit_1_XS | 导弹 → 导弹 → 导弹 |
| 依赖旧名称匹配 | 机枪 [ZN_YMS_18_LMG](../data/library/weapons/ZN_YMS_18_LMG/weapon.json) | 斗士原型机 | MG_Fire_1 / MG_Hit_1 | 机枪 → 机枪 → 机枪 |
| 已设预设 | 腕部光束枪 [Common_ArmBR_Pink](../data/library/weapons/Common_ArmBR_Pink/weapon.json) | 全装甲高达七号机、高达4号机[Bst]、高达5号机[Bst]、高达7号机、苍白骑士[宇宙战规格]、苍白骑士[宇宙战规格] [HADES] | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 已设预设 | 长光束步枪（连射） [EF_RX_78GP04G_LBR_BMG](../data/library/weapons/EF_RX_78GP04G_LBR_BMG/weapon.json) | 高达试作4号机 | Beam_Fire_1_Pink_S / Beam_Hit_1_S_Pink | 光束 → 光束枪 → 光束枪 · Pink |
| 已设预设 | 光束步枪 [ZN_AGX_04_LBR](../data/library/weapons/ZN_AGX_04_LBR/weapon.json) | 大丁草-4 | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 已设预设 | 光束机枪 [ZN_MS_14FS_BMG](../data/library/weapons/ZN_MS_14FS_BMG/weapon.json) | 勇士海军陆战队型[指挥官型] | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 已设预设 | 光束机枪（狙击） [ZN_MS_14JG_BMG](../data/library/weapons/ZN_MS_14JG_BMG/weapon.json) | 勇士J型、勇士J型[松永真专用机] | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 已设预设 | 光束步枪 [ZN_MS_17R_BR](../data/library/weapons/ZN_MS_17R_BR/weapon.json) | 加里波第α高机动型 | Beam_Fire_1_Yellow_S / Beam_Hit_1_S_Yellow | 光束 → 光束枪 → 光束枪 · Yellow |
| 照射专用 | 光束照射 [EF_Burstliner_BeamCannon](../data/library/weapons/EF_Burstliner_BeamCannon/weapon.json) | 爆裂炮 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 照射专用 · Pink |
| 照射专用 | 光束照射 [EF_HFA_78_3_MegaBeamCannon_BurstMode](../data/library/weapons/EF_HFA_78_3_MegaBeamCannon_BurstMode/weapon.json) | 重型全装甲7号机 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 照射专用 · Pink |
| 照射专用 | 高能米加发射器 [EF_RX_78_4_HighMegaLauncher](../data/library/weapons/EF_RX_78_4_HighMegaLauncher/weapon.json) | 高达4号机[Bst] | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 照射专用 · Pink |
| 照射专用 | 光束照射 [ZN_AMX_002_MegaBeamCannon](../data/library/weapons/ZN_AMX_002_MegaBeamCannon/weapon.json) | 路维·捷露 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 照射专用 · Yellow |
| 照射专用 | 光束照射 [ZN_MA_08_MegaBeamCannon](../data/library/weapons/ZN_MA_08_MegaBeamCannon/weapon.json) | 大扎姆、大扎姆[多兹鲁机] | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 照射专用 · Yellow |
| 照射专用 | 声子增幅炮 [ZN_MSM_10_HighBeamRifle](../data/library/weapons/ZN_MSM_10_HighBeamRifle/weapon.json) | 索克 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 照射专用 · Yellow |
| 照射专用 | 光束照射 [ZN_Skiure_BeamCannon](../data/library/weapons/ZN_Skiure_BeamCannon/weapon.json) | 斯科尔 | Beam_Fire_1_Pink / Beam_Hit_2_Pink | 照射专用 · Yellow |
| 格斗专用 | 腕部光束军刀 [Common_ArmBeamSaber_B](../data/library/weapons/Common_ArmBeamSaber_B/weapon.json) | 吉姆狙击特装型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 大型光束军刀 [Common_ArmBeamSaber_XL_F_GP_03D](../data/library/weapons/Common_ArmBeamSaber_XL_F_GP_03D/weapon.json) | 高达试作3号机[石斛兰] | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 冲撞 [Common_Cqb](../data/library/weapons/Common_Cqb/weapon.json) | 大魔重装型 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 格斗 [Common_Cqb_A](../data/library/weapons/Common_Cqb_A/weapon.json) | 玖阿格、索克、高机动型塞可缪搭载实验型扎古、吉翁号、塞可缪搭载实验型扎古、大魔加农一型、大魔加农二型、铁球后期型、吉姆加农、吉姆加农[空间战式样]、量产型钢加农、量产型钢加农［WD］ | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_A_L](../data/library/weapons/Common_Cqb_A_L/weapon.json) | 吉姆打击型、沙漠型吉姆、吉莱突击装甲型 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_B](../data/library/weapons/Common_Cqb_B/weapon.json) | 魔蟹、魔蟹[指挥官机]、魔蟹[夏亚专用机] | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_BF_B](../data/library/weapons/Common_Cqb_BF_B/weapon.json) | 实验型魔蟹、钢加农II、高达NT-1［全装甲］ | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_B_L_MSM_08](../data/library/weapons/Common_Cqb_B_L_MSM_08/weapon.json) | 佐寇克 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_Double_A](../data/library/weapons/Common_Cqb_Double_A/weapon.json) | 高战蟹 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_Double_L_A_Fixed_MAM_07](../data/library/weapons/Common_Cqb_Double_L_A_Fixed_MAM_07/weapon.json) | 格拉布罗 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_Double_L_A_Fixed_MA_05](../data/library/weapons/Common_Cqb_Double_L_A_Fixed_MA_05/weapon.json) | 比格罗 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_Double_L_A_Fixed_MA_06](../data/library/weapons/Common_Cqb_Double_L_A_Fixed_MA_06/weapon.json) | 瓦尔·瓦罗 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_F_MSM_04N](../data/library/weapons/Common_Cqb_F_MSM_04N/weapon.json) | 阿格盖 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Cqb_G_MSM_04N](../data/library/weapons/Common_Cqb_G_MSM_04N/weapon.json) | 阿格盖 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 近身格斗 [Common_Push_L_A](../data/library/weapons/Common_Push_L_A/weapon.json) | 布劳布罗、艾尔美斯、比格罗、瓦尔·瓦罗 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 光束匕首 [EF_BeamDagger_BF_B](../data/library/weapons/EF_BeamDagger_BF_B/weapon.json) | 吉姆防御特装型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束标枪 · BF [EF_BeamJavelin_BF_B](../data/library/weapons/EF_BeamJavelin_BF_B/weapon.json) | 苍白骑兵 [HADES] | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 双刃光束长矛 [EF_BeamLancer_BF_B](../data/library/weapons/EF_BeamLancer_BF_B/weapon.json) | 吉姆打击型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 双持光束长矛 [EF_BeamLancer_Double_DF](../data/library/weapons/EF_BeamLancer_Double_DF/weapon.json) | 吉莱完全特装型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束镐 [EF_BeamPickaxe_B](../data/library/weapons/EF_BeamPickaxe_B/weapon.json) | 水中型吉姆 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束镐 [EF_BeamPickaxe_BF_B](../data/library/weapons/EF_BeamPickaxe_BF_B/weapon.json) | 水中型高达 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber](../data/library/weapons/EF_BeamSaber/weapon.json) | 全装甲高达艾历克斯、吉姆加农［TB］、陆战型吉姆改［TB］ | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 · A [EF_BeamSaber_A](../data/library/weapons/EF_BeamSaber_A/weapon.json) | 全装甲高达、吉姆加农［WD］、吉姆改、吉姆改[宇宙配色]、吉姆寒冷地带式样、吉姆大功率型、沙漠型吉姆 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 · AF [EF_BeamSaber_AF_A](../data/library/weapons/EF_BeamSaber_AF_A/weapon.json) | 重高达、全装甲高达陆战型、吉姆加农II、装甲强化型吉姆、吉姆突击型、吉姆突击型[宇宙式样]、吉姆狙击型II、高达试作0号机、高达NT-1［全装甲］、吉莱标准装甲型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀AF[高出力] [EF_BeamSaber_AF_Charge](../data/library/weapons/EF_BeamSaber_AF_Charge/weapon.json) | G-3高达 | — / Cqb_Hit_1 | 光束格斗 · 普通 / 高出力 |
| 格斗专用 | 光束军刀 · AF（快速） [EF_BeamSaber_AF_Fast_A](../data/library/weapons/EF_BeamSaber_AF_Fast_A/weapon.json) | 全装甲高达［去甲］、全装甲高达七号机、高达4号机[Bst]、高达5号机[Bst]、高达7号机、苍白骑兵 [HADES]、苍白骑士[宇宙战规格]、吉莱 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber_AF_Large_Green_A](../data/library/weapons/EF_BeamSaber_AF_Large_Green_A/weapon.json) | 高达试作2号机 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber_BF_B](../data/library/weapons/EF_BeamSaber_BF_B/weapon.json) | 吉姆突击轻装甲型、吉姆夜巡者II、吉姆特装型、吉姆夜巡者、高达试作1号机、高达试作1号机[FB]、高达试作3号机、高达试作4号机、高达NT-1、枪手高达、高达6号机、吉莱轻装甲型、GLine 轻装甲型 Super Ultra Plus | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber_BF_Yellow_B](../data/library/weapons/EF_BeamSaber_BF_Yellow_B/weapon.json) | 大丁草-4、勇士海军陆战队型、勇士海军陆战队型[指挥官型]、勇士J型、勇士J型[松永真专用机]、斗士、斗士原型机 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 · 双持 · AALDF [EF_BeamSaber_Double_AALDF](../data/library/weapons/EF_BeamSaber_Double_AALDF/weapon.json) | 全装甲高达七号机、G-3高达、高达4号机[Bst]、高达5号机[Bst]、高达6号机、高达7号机、苍白骑士[宇宙战规格] [HADES]、吉莱标准装甲型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 双光束军刀 [EF_BeamSaber_Double_BBLDF](../data/library/weapons/EF_BeamSaber_Double_BBLDF/weapon.json) | 吉姆狙击型II［WD］、吉莱轻装甲型、GLine 轻装甲型 Super Ultra Plus | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber_Double_DE](../data/library/weapons/EF_BeamSaber_Double_DE/weapon.json) | 苍白骑士[宇宙战规格] [HADES] | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber_Double_L_A_Fixed_AMX_002](../data/library/weapons/EF_BeamSaber_Double_L_A_Fixed_AMX_002/weapon.json) | 路维·捷露 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber_E](../data/library/weapons/EF_BeamSaber_E/weapon.json) | 高达试作1号机[水中型] | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 · F [EF_BeamSaber_F](../data/library/weapons/EF_BeamSaber_F/weapon.json) | 重型全装甲7号机、吉姆打击型、吉莱突击装甲型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber_FL_Yellow](../data/library/weapons/EF_BeamSaber_FL_Yellow/weapon.json) | 德拉杰 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [EF_BeamSaber_F_FA_78_1B](../data/library/weapons/EF_BeamSaber_F_FA_78_1B/weapon.json) | 全装甲高达B型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 · F · 黄色 [EF_BeamSaber_F_Yellow](../data/library/weapons/EF_BeamSaber_F_Yellow/weapon.json) | 勇士海军陆战队型[指挥官型] | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 热能长矛 [EF_HSP_BF_B](../data/library/weapons/EF_HSP_BF_B/weapon.json) | 吉莱突击装甲型 | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 热能匕首 [EF_HeatDagger_E](../data/library/weapons/EF_HeatDagger_E/weapon.json) | 吉姆 斯巴达 | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 手部锚钩 [EF_RAG_79_Anchor](../data/library/weapons/EF_RAG_79_Anchor/weapon.json) | 水中型高达 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 手部锚钩 [EF_RAG_79_Anchor_L](../data/library/weapons/EF_RAG_79_Anchor_L/weapon.json) | 水中型吉姆 | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 热能斧 · A [ZN_HeatHawk_A](../data/library/weapons/ZN_HeatHawk_A/weapon.json) | 扎古II后期型[EFSF] | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 热能斧 · AF [ZN_HeatHawk_AF](../data/library/weapons/ZN_HeatHawk_AF/weapon.json) | 扎古II改 | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 热能斧 · F [ZN_HeatHawk_F](../data/library/weapons/ZN_HeatHawk_F/weapon.json) | 兹达F、扎古II改[指挥官式样]、扎古II狙击型、扎古II高机动型R-2、扎古II高机动型R-2[强尼专用机]、扎古II高机动型R-2[松永真专用机] | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 热能军刀 · AF [ZN_HeatSaber_AF_A](../data/library/weapons/ZN_HeatSaber_AF_A/weapon.json) | 大魔F、大魔热带型、大魔热带型[0083]、力克大魔II、多瓦兹 | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 热能军刀 [ZN_HeatSaber_BF_B](../data/library/weapons/ZN_HeatSaber_BF_B/weapon.json) | 多瓦吉 | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 热能剑 [ZN_HeatSword_BF_B](../data/library/weapons/ZN_HeatSword_BF_B/weapon.json) | 佐寇克 | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 大型热能斧 [ZN_LargeHeatHawk_A_A](../data/library/weapons/ZN_LargeHeatHawk_A_A/weapon.json) | 大魔高速实验型 | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 大型热能斧 [ZN_LargeHeatHawk_Half_F](../data/library/weapons/ZN_LargeHeatHawk_Half_F/weapon.json) | 大魔高速实验型 | — / Cqb_Hit_1 | 热能格斗 |
| 格斗专用 | 近身格斗 [ZN_MA_08_Shock_A](../data/library/weapons/ZN_MA_08_Shock_A/weapon.json) | 大扎姆、大扎姆[多兹鲁机] | — / Cqb_Hit_1 | 格斗专用 |
| 格斗专用 | 光束骑枪 [ZN_MS_15B_BeamLance_B2](../data/library/weapons/ZN_MS_15B_BeamLance_B2/weapon.json) | 强人克里格 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束骑枪 [ZN_MS_15B_BeamLance_BF_B](../data/library/weapons/ZN_MS_15B_BeamLance_BF_B/weapon.json) | 强人高机动型、强人海军陆战队型、强人海军陆战队型[指挥官]、强人克里格 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束薙刀 [ZN_TwinBeamSword](../data/library/weapons/ZN_TwinBeamSword/weapon.json) | 勇士［TB］ | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束薙刀 [ZN_TwinBeamSword_A](../data/library/weapons/ZN_TwinBeamSword_A/weapon.json) | 勇士、勇士加农 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束薙刀 [ZN_TwinBeamSword_AF](../data/library/weapons/ZN_TwinBeamSword_AF/weapon.json) | 勇士［VD］ | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束薙刀 [ZN_TwinBeamSword_AF_A](../data/library/weapons/ZN_TwinBeamSword_AF_A/weapon.json) | 勇士高机动型、勇士高机动型[强尼专用机]、勇士指挥官型、勇士[夏亚专用机] | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束薙刀 [ZN_TwinBeamSword_BF_B](../data/library/weapons/ZN_TwinBeamSword_BF_B/weapon.json) | 勇士陆战型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束薙刀 [ZN_TwinBeamSword_C](../data/library/weapons/ZN_TwinBeamSword_C/weapon.json) | 勇士［VD］ | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束骑枪 [ZN_YMS_15E_Lance_BF_B](../data/library/weapons/ZN_YMS_15E_Lance_BF_B/weapon.json) | 强人艾欧斯 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [ZN_YMS_15_BeamSaber_B2](../data/library/weapons/ZN_YMS_15_BeamSaber_B2/weapon.json) | 量产型强人、强人加农型 | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [ZN_YMS_15_BeamSaber_B3](../data/library/weapons/ZN_YMS_15_BeamSaber_B3/weapon.json) | 加里波第α高机动型、强人、强人[马克贝机] | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [ZN_YMS_15_BeamSaber_BF_B](../data/library/weapons/ZN_YMS_15_BeamSaber_BF_B/weapon.json) | 加里波第α | — / Cqb_Hit_1 | 光束格斗 |
| 格斗专用 | 光束军刀 [ZN_YMS_15_BeamSaber_F](../data/library/weapons/ZN_YMS_15_BeamSaber_F/weapon.json) | 强人、强人[马克贝机] | — / Cqb_Hit_1 | 光束格斗 |
