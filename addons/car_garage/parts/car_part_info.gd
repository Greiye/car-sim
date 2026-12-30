class_name CarPartInfo
extends Resource
## One kind of part: what it is called, what it costs and what it is attached to.

@export var id := &""
@export var label := ""
@export var group := ""
@export_multiline var about := ""
@export var price := 100
@export var bolts := 4
## The car cannot leave the garage without this part.
@export var needed_to_roll := false
## Parts that must be off before this one can come off or go on.
@export var behind: Array[StringName] = []
## Parts that must be on before this one can go on.
@export var mounts_on: Array[StringName] = []
## Which way the part comes off, in the car's space. X points away from the car's middle.
@export var way_out := Vector3.UP
