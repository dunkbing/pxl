package lang

// The language reference agents get (MCP eval tool description, `pxl spec`).
// Keep it short: it is paid for in tokens on every session.
SPEC :: `pxl script: one statement per line, // comments. Coordinates are canvas pixels, (0,0) top-left.
Colours are palette KEYS (one char; see the legend of a look) or #rrggbb[aa].
  sprite W H [indexed|rgba|gray] [pico8]   new file only; empty palette unless pico8 (keys 1..g)
  color k #8ccf63                      bind key k (adds the colour to the palette)
  ramp abcd #2a1a2e #ffe8a0            keys a..d = hue-shifted ramp dark->light
  ramp abcde #c0503a                   ramp around a base colour (middle key)
  palette sweetie16                    keys 1..9,a.. = a preset: pico8 sweetie16 db16 endesga32 gameboy
  remap a:b,c:d [everywhere]           recolour this layer+frame (everywhere: all layers, frames)
  layer NAME [blend=multiply] [opacity=0..255] [hidden|visible]   select/create;
                                       "quote names with spaces"; right after sprite, names Layer 1
  frame N [from M] [dur=MS]            select frame; N = count creates one (copy of M)
  NAME = REGION                        name a region (kept for this session)
  fill REGION KEY    erase REGION      paint / clear on the current layer+frame
  flip REGION h|v                      mirror a region in place
  rotate REGION 90|180|270             rotate clockwise in place;  scale REGION 2..8  enlarge from top-left
  copy REGION DX DY [from=LAYER] [frame=N] [remap=l:b,h:B]   stamp opaque pixels, shifted;
                                       remap swaps keys (near limb -> far limb)
  move DX DY                           shift the current layer's cel in the current frame
  offset DX DY                         shift everything: all layers, frames and named regions
  canvas W H [ANCHOR]                  resize; ANCHOR (default center) is where the art stays:
                                       canvas 40 44 bottom adds headroom above a character
  tag NAME FROM TO [forward|reverse|pingpong]
  grid X Y [mirror] [clear] [name=NAME]   rows of keys until a line "end";
    ..kk..                             '.' keep, '_' erase; short rows pad with '.';
    .kggk.                             mirror appends each row reversed; clear wipes the cel first
  end
  let hy = 22                          variable (2+ chars), substituted as a word; numbers take
                                       + - * / %: rect(hx+1,hy,2,2); in statements use ( ): move (dx*2) 0
  def leg hx hy col ... end            reusable block (a grid inside = a stamp); call: leg 16 22 l
  for fr in 0..5 ... end               run the block for fr = 0,1..5; let and def last for this script only
REGION: rect(x,y,w,h[,hollow]) ellipse(x,y,w,h[,hollow]) circle(cx,cy,r[,hollow])
  line(x0,y0,x1,y1,...[,thin]) poly(x,y,x,y,x,y,...) flood(x,y) color(KEY) layer(NAME) all()
  text(x,y,"HP 3!") (3x5 font, 4 px per char)
  outline(R[,corners|thin]) thin(R) edge(R) side(R,DIR) rim(R,DIR) shift(R,dx,dy) checker(R[,odd])
  bayer(R,0..16) and names; combine left to right with & | - (and, or, minus),
  ~R inverts, ( ) groups. DIR: left right top bottom top_left top_right bottom_left bottom_right.
  thin: drop L-shaped corner doubles (pixel-perfect 1 px lines).
  rim(R,top_left) = lit edge; R - shift(R,-2,-2) = shadow crescent away from top-left light.
Example: sprite 16 16  ramp abc #3a8f5c  color k #1a1020  layer body  ball = circle(8,8,6)
  fill ball b  fill ball - shift(ball,-2,-2) a  fill rim(ball,top_left) & ball c  fill outline(ball) k
`
