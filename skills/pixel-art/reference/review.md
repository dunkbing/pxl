# Review a sprite

Use the native-size render for recognition, integer zoom for edges, and the layer grid for exact positions. Fix the largest visible problem first and check the result again.

| Symptom | Check | Smallest useful fix |
|---|---|---|
| Subject or prop is hard to recognize | Reduce the sprite to its silhouette and inspect the negative spaces at 1× | Separate a merged prop or limb, or enlarge its defining shape |
| Flat or muddy materials | Compare adjacent colors in grayscale and across material boundaries | Separate the base values, then reserve the brightest accent for the focal point |
| Pillow shading or banding | Compare light directions and look for parallel contours or aligned shade endpoints | Move a shadow to the far side, vary its width, or break an aligned endpoint |
| Jaggies or noisy texture | Follow the pixel runs around a contour and inspect lone pixels against the intended background | Regularize the runs and merge accidental specks into clusters |
| Edit landed in the wrong place | Check frame, layer, grid coordinates, and palette legend | Correct the target and apply a small patch, then read it back |
| Part shimmers across frames | Compare stationary features at identical coordinates | Copy the unchanged layer or patch the few drifting pixels |
| Motion feels stiff or hitches at the loop | Watch playback and compare the silhouette at contacts, extremes, and the seam | Adjust the key pose or its hold, then replay |
| Tile reads as a grid | Inspect seams and bright landmarks in a 3×3 repeat | Continue the broken cluster over the edge or lower the repeated landmark's contrast |

Keep isolated eyes, glints, or other one-pixel details when they improve the native-size read. Inspect a sprite on the intended background when available. For delivery, check the requested dimensions, transparent margins, frame order and timing, and any exported files that belong together.
