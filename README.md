# Zombie X

First-person survival horror shooter for Android, built with Godot 4.3 (GL Compatibility renderer).

Ten waves. Seventy-five zombies. One shotgun. A very dark room.

## Controls

**Android**
- Left side: drag to move (push all the way to sprint)
- Right side: drag to look
- FIRE: shoot (hold to keep firing)
- Top bar: flashlight, reload, jump, pause

**Desktop (testing)**
WASD move, mouse look, left click fire, R reload, F flashlight, Space jump, Esc pause.

## Gameplay

- Waves I to X. Wave N has N+2 zombies, 75 in total.
- Wave I: one zombie charges from the front, one stalks you from behind, one hides and ambushes.
- Heavy brutes join from wave VI.
- Lights begin to fail after wave III. By the end you only have your flashlight, and it is not reliable.
- Headshots deal double damage. Zombies sometimes drop shells and medkits.
- Sensitivity can be changed on the main menu and the pause screen.

## Project layout

- `scripts/main.gd` waves, lighting, spawning, save data
- `scripts/zombie.gd` zombie roles and behaviour
- `scripts/player.gd` movement and the SPAS-12
- `scripts/hud.gd` menus and in-game interface
- `assets/audio/` generated sound effects
- `assets/models/` map, zombie and shotgun

## Credits

- Directed by Sakib
- Map "Fps Tdm Map" by Riyan, CC BY 4.0: https://sketchfab.com/3d-models/fps-tdm-map-b4f318d2de4749a59b63c66c6a274585
- "Zombie" by Giuseppe (losko), CC BY 4.0: https://sketchfab.com/3d-models/zombie-c3601a06fc3345d29fe0bbd329fe7541
- "SPAS Shotgun" by TORI106, CC BY 4.0: https://sketchfab.com/3d-models/spas-shotgun-fea7b12a18d24b8da18d8019f82496b9
- Fonts: Creepster, Rajdhani, Oswald (SIL OFL)
