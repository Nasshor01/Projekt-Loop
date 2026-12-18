# Simulátor soubojů a snímání obrazovek

Dva nástroje, které spouštějí skutečnou hru bez okna (headless). Díky nim jde hru testovat
a ladit bez ručního hraní.

## 1. Simulátor soubojů (`combat_sim.tscn`)

Bot hraje **skutečné souboje**: stejná BattleScene, AI nepřátel, karty i artefakty jako ve hře.
Běží přibližně 12× rychleji než reálný čas a jedna bitva trvá asi 3–8 s. Na konci
zapíše jeden řádek JSON za každou bitvu.

```bash
# z kořene projektu (Godot 4.4)
godot --headless res://tools/sim/combat_sim.tscn -- out=sim.jsonl mode=artifacts reps=6
godot --headless res://tools/sim/combat_sim.tscn -- out=combos.jsonl mode=combos n=80
godot --headless res://tools/sim/combat_sim.tscn -- out=base.jsonl mode=baseline n=40
```

Režimy:

| mode | co dělá |
|------|---------|
| `artifacts` | **Párový test.** Každý artefakt sám hraje stejné souboje (stejný seed i encounter) jako hra bez artefaktu. Rozdíl ve výhrách a HP je jeho skutečný dopad. `dirs=rare,legendary` omezí výběr na vybrané složky katalogu. |
| `combos` | Náhodné kombinace 3–6 artefaktů, tedy právě ty „šílené věci“, které nikdo ručně nezkoušel. |
| `baseline` | Bez artefaktů, postupně přes všechny úrovně encounterů (easy → boss). |

Hlídá se:
- **softlock** (bitva neskončí do 90 s reálného času) a limit 30 tahů
- **karta zaseknutá** v „processing“
- HP nad maximem, blok > 200, energie > 15, ruka > 12 karet, max HP > 200
- status, který uteče přes 60 (nekonečná síla apod.), a HP nepřítele přes 3× maximum
- všechny `SCRIPT ERROR` výpisy. V logu je ohraničují značky `SIM_BATTLE_BEGIN/END`,
  takže je jasné, která bitva chybu způsobila.

Vyhodnocení:

```bash
python3 tools/sim/report.py sim.jsonl sim.log
```

Bot je jednoduchý a „hladový“: nejdřív zahraje buffy a lízání karet, pak útok na nepřítele
s nejnižším HP, potom blok, a když nemá co hrát, jde k nejbližšímu nepříteli. Hraje hůř než
dobrý hráč, takže **absolutní** procento výher neber doslova. Spolehlivé je **srovnání**:
artefakt proti baseline nebo úprava proti stavu před úpravou.

## 2. Snímání obrazovek (`tools/capture/capture.tscn`)

Vyrenderuje hlavní obrazovky do PNG: výběr postavy, mapu, souboj, tooltip, odměny, vesnici
s detailem Knihovny a obchod. Hodí se ke kontrole vizuálních změn bez klikání.

```bash
xvfb-run godot --rendering-driver opengl3 --resolution 1280x720 res://tools/capture/capture.tscn -- out=/tmp/shot_
```
(Na Windows stačí spustit bez `xvfb-run`.)
