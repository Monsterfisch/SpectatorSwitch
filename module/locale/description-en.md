# Spectator Switch

Version 1.0.21

Take players out of a skirmish so they only watch, and switch it on and off in the setup
without restarting the game.

**Single player**
- In the skirmish setup, click the **eye** button under the map description (or press **S** -
  you can pick another key). Your row goes away and the slot is free for an AI; the eye lights up.
  Click it again and you are back.
- Saves you load while spectator mode is on are watched too (you do not control anyone).

**Multiplayer (host only) - experimental**
- Above the player list there is a small eye for every human row. Click it and that player
  becomes a spectator: their row is free for an AI, and in the game they only watch.
  The eye stays lit in their old row; click it to bring them back.
- A returning spectator goes into the first free row; when there is none, they replace the
  AI in the last row.
- With spectators the game can start with only one human playing.
- Every player needs this module (all game copies must have the same modules anyway).

**Colours (host only, single and multiplayer)**
- Click a player's coloured shield in the player list: a line of the 8 coloured shields opens
  over the names. Click one to give that colour to the player. When another player already has
  that colour, the two swap (the player you clicked gets it).
- Click the shield again to keep the line open, or another player's shield to move it there.
  Click anywhere else to close it without changing anything.

**Both**
- Hover any eye for its help line.
- It is the same as UCP's "Spectator mode", only switchable. Do not turn that one on as well.
- The button pictures are in `images/` in the module folder (`spectate_*.png`, `row_*.png`, `picker_back.png` behind the colour shields);
  replace them with your own PNGs of the same size if you like.
