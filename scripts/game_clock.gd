class_name GameClock
extends RefCounted
## Game time in seconds, advanced by the match every physics tick.
## Used instead of the wall clock so tests can run the game faster than real time.

static var now := 0.0
