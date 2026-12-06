## Slapdash passive: a single-target swing the owner misses from 2+ tiles lands
## on a random unit next to the target instead, friends included. A drawback
## with a niche: throw into a crowd of foes, never at a foe next to a friend.
##
## A query hook (strays_on_miss), asked by CombatExchange.execute_single_hit's
## miss path; CombatExchange._stray_hit picks the neighbour and lands the hit.
class_name SlapdashPassive
extends CombatEffect


func strays_on_miss() -> bool:
	return true
