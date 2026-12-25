@tool
extends Resource
class_name WorldAssetConfig

## Centralized Asset-Swap Registry for WorldGenerator.
## Assign any .glb / .tscn PackedScene in the Inspector to replace procedural meshes.

@export_group("Characters & Enemies")
@export var player_goblin_scene: PackedScene
@export var dark_knight_enemy_scene: PackedScene
@export var wizard_enemy_scene: PackedScene
@export var castle_boss_scene: PackedScene

@export_group("Architecture & Props")
@export var realistic_castle_wall: PackedScene
@export var realistic_castle_tower: PackedScene
@export var realistic_village_house: PackedScene
@export var realistic_ruin_arch: PackedScene

@export_group("Foliage & Nature")
@export var realistic_pine_tree: PackedScene
@export var realistic_oak_tree: PackedScene
@export var realistic_boulder: PackedScene
