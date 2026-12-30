# 路人生活动作来源

在项目根目录运行 `/home/box/bin/godot --headless --path . -s tools/bake_npc_life.gd`。原始文件以 `/workspace/notes/wip/gb188/src/` 为根目录，仅供离线烘焙。输出在 `assets/npc/anim/npc_life.res` 和同名 JSON。骨架使用 MPFB 的 53 个关节，朝向 +Z。每个片段有 53 条旋转轨和一条骨盆位置轨，水平位移由路人控制器负责。

| 片段 | 来源库 | 文件 | 原片段 | 许可 |
|---|---|---|---|---|
| sit_floor_enter | [KayKit][k] | kaykit/Rig_Medium_Simulation.glb | Sit_Floor_Down | CC0 |
| sit_floor_idle | [KayKit][k] | kaykit/Rig_Medium_Simulation.glb | Sit_Floor_Idle | CC0 |
| sit_floor_exit | [KayKit][k] | kaykit/Rig_Medium_Simulation.glb | Sit_Floor_StandUp | CC0 |
| sit_talk | [UAL1][u1] + [KayKit][k] | ual/UAL1_Standard.gltf + kaykit/Rig_Medium_Simulation.glb | Sitting_Talking_Loop + Sit_Floor_Idle | CC0 |
| lie_down | [KayKit][k] + [UAL2][u2] | kaykit/Rig_Medium_Simulation.glb + ual/UAL2_Standard.fbx | Lie_Down + LayToIdle | CC0 |
| lie_idle | [KayKit][k] + [UAL2][u2] | kaykit/Rig_Medium_Simulation.glb + ual/UAL2_Standard.fbx | Lie_Idle + LayToIdle | CC0 |
| lie_standup | [KayKit][k] + [UAL2][u2] | kaykit/Rig_Medium_Simulation.glb + ual/UAL2_Standard.fbx | Lie_StandUp + LayToIdle | CC0 |
| crawl | [KayKit][k] | kaykit/Rig_Medium_MovementAdvanced.glb | Crawling | CC0 |
| swim_idle | [UAL1][u1] | ual/UAL1_Standard.gltf | Swim_Idle_Loop | CC0 |
| swim_fwd | [UAL1][u1] | ual/UAL1_Standard.gltf | Swim_Fwd_Loop | CC0 |
| talk | [UAL1][u1] | ual/UAL1_Standard.gltf | Idle_Talking_Loop | CC0 |
| look | [UAL1][u1] | ual/UAL1_Standard.gltf | Idle_Loop，叠加左右转头 | CC0 |
| hit_head | [UAL1][u1] | ual/UAL1_Standard.gltf | Hit_Head | CC0 |
| hit_chest | [UAL1][u1] | ual/UAL1_Standard.gltf | Hit_Chest | CC0 |
| death | [UAL1][u1] | ual/UAL1_Standard.gltf | Death01 | CC0 |
| talk_phone | [UAL2][u2] | ual/UAL2_Standard.fbx | Idle_TalkingPhone_Loop | CC0 |
| fold_arms | [UAL2][u2] | ual/UAL2_Standard.fbx | Idle_FoldArms_Loop | CC0 |
| hit_knockback | [UAL2][u2] | ual/UAL2_Standard.fbx | Hit_Knockback | CC0 |
| getup | [UAL2][u2] | ual/UAL2_Standard.fbx | LayToIdle | CC0 |
| limp_walk | [CMU][cmu] | cmu/91_24.bvh | 91_24 HurtLegWalk | CMU 免费许可 |
| hurt_walk | [CMU][cmu] | cmu/91_26.bvh | 91_26 HurtStomachWalk | CMU 免费许可 |
| scared | [CMU][cmu] | cmu/79_73.bvh | 79_73 scared | CMU 免费许可 |

Kay Lousberg 的 KayKit Character Animations 及 Quaternius 的 Universal Animation Library 1、2 Standard 使用 [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)。UAL2 导入后片段名带有 `Armature|` 前缀。坐姿谈话保留地坐的下肢姿势，卧姿在接地阶段混入 LayToIdle 的仰卧首帧。游泳以水面为零点。

CMU 片段取自 Carnegie Mellon University Graphics Lab Motion Capture Database，截取连续动作后对首尾做交叉淡化。The data used in this project was obtained from [mocap.cs.cmu.edu][cmu]. The database was created with funding from NSF EIA-0196217.

[k]: https://kaylousberg.itch.io/kaykit-character-animations
[u1]: https://quaternius.com/packs/universalanimationlibrary.html
[u2]: https://quaternius.com/packs/universalanimationlibrary2.html
[cmu]: http://mocap.cs.cmu.edu/
