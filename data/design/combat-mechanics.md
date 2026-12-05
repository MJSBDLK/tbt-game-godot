// Many more to come
ElementalType
0: Simple // like 'normal' - the default type.
+ Chivalric
+ Electric
+ Fire
+ Heraldic
+ Gentry
+ Gravity
+ Obsidian (special type)
+ Occult
+ Plant
<!-- + Plasma -->
+ Void

Move power
+ as a rough guide, use these values
- very low: 0-2
- low: 3
- mid-low: 5
- mid: 7
- mid-high: 9
- high: 11
- very high: 13
- extreme: 15
- cataclysmic: 17-20

DamageType
+ Physical
+ Special

StatusEffect
++ None
+ Burn - damage over time, reduced physical attack
+ ChainLightning - adjacent unit takes ½ damage, next adjacent takes ¼, ⅛, until damage < 1
+ Gravity - slows movement, hampers attacks
+ Herald (take extra damage from herald moves or whatever)
+ Rooted - stops movement
+ Void - locks a random move or passive per stack, up to 3 stacks

TargetType
+ Enemy
+ Ally
+ Self
+ Point
// These will be in arrays, e.g. [Enemy] = only target enemy,
// or [Ally, Self] = anyone on your team

AoE (decided 2026-12-05; not built yet: area damage still uses the
`areaOfEffect` radius, see todo.md "Area shapes")
+ A shape is a picture. Up = away from the user; the middle cell is where
  the move lands, so width and height are odd.
+ `1` = full hit, `2` = splash, `.` = nothing. Splash is half damage with no
  status roll, unless a move says otherwise.
+ A cross with splash:
    ". 2 ."
    "2 1 2"
    ". 2 ."
+ Shorthand names expand to pictures: diamond(N), row(N), line(N), ring(N).
+ In game: the move chip's target glyph draws the picture (X = full, dot =
  splash; ui-style-guide "Glyph growth"), and the board paints the
  footprint while aiming.

Diagonals
+ Range counts orthogonal steps, so a diagonal neighbour is 2 away.
+ A direction (a shove, a facing, the attack animation) follows the longer
  axis of the offset; an exact diagonal goes sideways (east or west).
+ Uneven shapes (rows, lines, cones) fire only along the user's row or
  column, so they never land on a diagonal. Even shapes (cross, diamond,
  ring) aim anywhere. Revisit if playtesters don't like it.