package lang

// The language reference agents get (MCP eval tool description, `pxl spec`).
// Keep it short: it is paid for in tokens on every session.
SPEC :: `pxl script: one statement per line, // comments. Coordinates are canvas pixels, (0,0) top-left.
Colours are palette KEYS (one char; see the legend of a look) or #rrggbb[aa].
  sprite W H [indexed|rgba|gray]      only for a new file
  color k #8ccf63                      bind key k (adds the colour to the palette)
  ramp abcd #2a1a2e #ffe8a0            keys a..d = hue-shifted ramp dark->light
  ramp abcde #c0503a                   ramp around a base colour (middle key)
  layer NAME [blend=multiply] [opacity=0..255] [hidden|visible]   select/create
  frame N [from M] [dur=MS]            select frame; N = count creates one (copy of M)
  NAME = REGION                        name a region (kept for this session)
  fill REGION KEY    erase REGION      paint / clear on the current layer+frame
  flip REGION h|v    copy REGION DX DY [from=LAYER] [frame=N]    move 0 -1 (cel)
  tag NAME FROM TO [forward|reverse|pingpong]
  grid X Y [mirror] [name=NAME]        rows of keys until a line "end";
    ..kk..                             '.' keep, '_' erase; all rows same width;
    .kggk.                             mirror appends each row reversed
  end
REGION: rect(x,y,w,h[,hollow]) ellipse(x,y,w,h[,hollow]) circle(cx,cy,r[,hollow])
  line(x0,y0,x1,y1,...) poly(x,y,x,y,x,y,...) flood(x,y) color(KEY) layer(NAME) all()
  outline(R[,corners]) edge(R) side(R,DIR) rim(R,DIR) shift(R,dx,dy) checker(R[,odd])
  bayer(R,0..16) and names; combine left to right with & | - (and, or, minus),
  ~R inverts, ( ) groups. DIR: left right top bottom top_left top_right bottom_left bottom_right.
  rim(R,top_left) = lit edge; R - shift(R,-2,-2) = shadow crescent away from top-left light.
Example: body = circle(8,8,6)  fill body c  fill body - shift(body,-2,-2) 3  fill outline(body) 1
`
