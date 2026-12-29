# Card ratings for Jade Monsoon v0.11.2

Choose a faction or find a card by name. The review covers all 350 cards, including the 15 headquarters that every commander receives. Each faction lists headquarters, units, heroes, facilities, tech, tactics and events in that order.

[House Solari](#house-solari) · [7th Riverine](#7th-riverine) · [Mycelial Choir](#mycelial-choir) · [Kuro-Noir](#kuro-noir) · [Rusted Chorus](#rusted-chorus) · [Mercenaries](#mercenaries) · [Coalition Gold](#coalition-gold)

## How to read a rating

A rating estimates what the card lets a deck do. It accounts for the resources needed during a match, when a unit can reach a useful position, legal targets, how long the effect lasts, available substitutes and the opponent’s responses. Printed deck points constrain the test lists. They do not set the rating. Foil and regular copies play identically.

| Rating | What earns it |
| --- | --- |
| **5** · Defining | Can define a deck or force specific answers. |
| **4** · Strong | Strong across several decks or excellent in a particular role. |
| **3** · Useful | Useful when the deck needs that role. |
| **2** · Narrow | Needs a specific matchup or a substantial setup. |
| **1** · Hard to justify | A routine alternative or the existing HQ usually covers the job. |

## How often cards appear

A Common can earn a 5. Players need access to supply, anti-air and defensive responses early enough to build counters. Rarity also reflects how much a card changes a battle, how specialised its use is and how often opponents should encounter it. Wizards discusses these considerations in [Quite the Rarity](https://magic.wizards.com/en/news/making-magic/quite-rarity-2018-03-12) and the case for competitive Commons in [Common Courtesy](https://magic.wizards.com/en/news/making-magic/common-courtesy-2002-06-10).

An arrow shows a rarity change from v0.11.1, with the reason in italics. Eighteen cards became rarer and 27 became easier to find. The [collection guide](README.md#start-playing) covers pack odds, same-rarity shards and duplicate burns.

| Collection | 1 | 2 | 3 | 4 | 5 | Total |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Common | 2 | 10 | 42 | 43 | 7 | 104 |
| Uncommon | 0 | 12 | 56 | 32 | 3 | 103 |
| Rare | 0 | 4 | 40 | 38 | 10 | 92 |
| Epic | 0 | 1 | 9 | 16 | 10 | 36 |
| Granted HQs | 0 | 0 | 9 | 6 | 0 | 15 |
| All cards | 2 | 27 | 156 | 135 | 30 | 350 |

## How the ratings were checked

The first ratings came from the mechanics. The follow-up used 70,224 simulated matches under v0.11.1 combat rules. That version has the same card effects and unit stats. Neural and heuristic AI each played both sides on identical schedules. The two seats and pilots replay the same deals, so those games are related.

- In 35,760 ordinary games, the tests changed one copy in a 30-card deck or changed the HQ in command. Each packable card appeared in two deck contexts. The other 29 slots could already include a copy.
- Another 31,104 games tested 324 cards already in the opening six. The game sets aside 11 forward bases during those deals. Headquarters start in play.
- In 3,360 games, fourteen alternatives appeared in six direct comparisons. One candidate took the final slot in four decks per comparison. These decks contained no additional copies of the candidates.

The figures below describe these pilots on specific decks and maps. Changing the other cards can change both the ability to pay and the value of a counter. [17Lands explains why a deck’s win rate alone can mislead](https://blog.17lands.com/posts/using-win-rate-data/). Differences of a few wins can easily depend on the deals.

### Does higher rarity predict wins?

Each number is the average gain in percentage points for the tested card over other legal choices in its slot. Every packable card gets equal weight. The last column restricts the comparison to other cards of its type, such as other heroes. It reuses normal games, omitting decks where the slot had only one option of that type.

| Rarity | Cards in packs | Heroes | Normal shuffle | Same type only |
| --- | ---: | ---: | ---: | ---: |
| Common | 104 | 0 | -0.32 | +0.12 |
| Uncommon | 103 | 1 | -0.76 | -0.25 |
| Rare | 92 | 18 | +0.12 | -0.25 |
| Epic | 36 | 14 | +2.79 | +0.56 |

The Epic advantage shrank when comparing like types. Most heroes sit in Rare and Epic, and adding a hero to a list without one can change what it can do. The experiments change the card, so these figures cannot isolate an effect of rarity itself.

For example, the Common Canopy Spine-Flak won 136 of 240 games, the Rare Needle-Spire Watcher won 131 and the neutral Freelance Flak Half-Track won 129. The pilots disagreed about the best option. A new player can reasonably start with a Common and spend Rare shards elsewhere.

A separate early collection test followed 120 simulated players through their first 20 matches. They chose recipes from cards they browsed without a list of the strongest cards. Collectively they owned 350 different names and included 326 in their decks. Each player built one deck, with 24 decks per primary faction. Each pilot then played 3,840 games with those decks. A play count here means the deck drew that name and the pilot played a card of that name in the same game. These counts can reflect the mix of resources, the opponent and the pilot’s choices.

## House Solari

| Card | Type | Rating | Rarity | Use and limitations |
| --- | --- | ---: | --- | --- |
| Bastion Aurelia | HQ | 3 | Rare | Five supply sustains a wide ground push. The other Solari bases surrender one hex of supply for stronger deployment or information. |
| Orbital Carrier Helios | HQ | 3 | Rare | Turns ordinary infantry into forward deployments. Radar alone cannot stop orbital drops, so deny sight to the landing area.<br>A specialist choice for infantry. Five fixed decks returned 140 wins in 240 games here and 152 under Sun-Gate. Check how many of your troops can actually use the drop before choosing this HQ. |
| Sun-Gate Orbital Bastion | HQ | 4 | Rare | Three range, radar and tactical development give an immediate defensive package. Focus the assault elsewhere to limit the guns. |
| Aegis Logistics Barge | Unit | 3 | Rare | Airborne supply and two seats move troops over a blocked lane. A flak screen can trap the whole investment. |
| Aegis Pavise Cohort | Unit | 4 | Common | Pavise repeatedly absorbs damage from enemies outside return range. A close attacker can disable its protection for that combat. |
| Archon Siege-Seraph | Unit | 4 | Epic | Siege and breakthrough on a six-HP body are dangerous near an HQ. Force a long approach under armour-piercing fire. |
| Archon Strider Mk.IX | Unit | 4 | Epic | Combines Barrage with breakthrough in a six-HP assault piece. Its armour attracts siege fire while it closes to range two. |
| Aurelian Breacher APC | Unit | 2 | Uncommon | A mobile spawn that doubles as a siege threat. Its two seats need passengers and its short weapon range needs cover.<br>Both pilots lost ground on ordinary deals and in the opening test. They deployed the Breacher on 37 of 83 ordinary draws. Choose it when the passengers need to reach a defended structure. |
| Aurelian Fusiliers | Unit | 3 | Common | A cheap partner for a mixed formation. Bring a second subtype for the extra die and avoid protracted ranged exchanges. |
| Corona Suppression Tank | Unit | 3 | Rare | Suppress limits casualties on an assault and armour absorbs ordinary hits. Long-range Barrage is the difficult matchup. |
| Crown-Guard Strider | Unit | 4 | Rare | Five HP, Suppress and breakthrough make a durable push through a screen. Punish the approach before it reaches range two. |
| Gilded Outriders | Unit | 4 | Common | Three move and four recon on a cheap flyer give Solari an early objective threat. Flak blocks the most direct path. |
| Gilded Rail-Skimmer | Unit | 4 | Uncommon | A fast flak escort that adds dice to a joint attack. Its two-hex range makes advance positioning essential. |
| Gilded Trench Pioneers | Unit | 4 | Common | Low-cost Siege threatens structures and heavy units alike. Short reach makes smoke or forward deployment valuable. |
| Helios Flak Interceptor | Unit | 4 | Common | Three attack on common anti-air makes it useful even against ground forces. Three-hex fire can exploit its short return range. |
| Helios Gun-Frigate | Unit | 5 | Epic | Range-three airborne Barrage with radar finds hidden targets and cracks armour. Prepare flak before it takes a firing position. |
| Helios Recon Probe | Unit | 4 | Common | Two resources buy mobile radar and four recon without spending Manpower. Fragile when sent ahead without support. |
| Orbital Drop Lancers | Unit | 5 | Rare | Deploy up to five hexes forward and threaten structures through a screen. Deny sight or use an ion storm to contain the drop. |
| Seraphim Assault Shuttle | Unit | 4 | Uncommon | A pod deployment followed by airborne mobility creates a second angle of attack. Ion storms and flak limit the two stages differently. |
| Sol-Pattern Heavy Tank | Unit | 3 | Uncommon | Works as the armoured partner in a mixed push. Do not expose the formation to an unopposed siege or Barrage unit. |
| Solar Cataphract Walker | Unit | 3 | Uncommon | Four attack and breakthrough punish a defended objective. Short reach and Heavy Armor invite a Barrage response. |
| Solar Tribunal Rangers | Unit | 4 | Rare | Four-hex precision fire threatens heroes behind a front line. Spying requires a much closer approach. |
| Sun-Arc Light Battery | Unit | 3 | Uncommon | Four-hex Barrage can pressure armour without using any Resin. The three-Alloy payment competes with building a stronger front line.<br>The pilots played this copy in 108 of 240 games, compared with 189 for the Field Mortar. It remains an option for lists short of Resin. Three Alloy is a real constraint in the tested decks. |
| Sun-Guard Flank Lancers | Unit | 4 | Uncommon | Vanguard and three move accelerate a joint attack. A second subtype or another army turns that position into a dice advantage. |
| Sunburst Field Mortar | Unit | 5 | Uncommon → **Rare** | Four attack with range five can dominate an open lane. Aircraft and hidden flanks threaten its three HP.<br>The extra hex of reach and different resource mix paid off in the comparison with the Light Battery. The heuristic pilot gained 12 wins and Neural gained one. Check your access to Resin before committing.<br><em>Four attack at five hexes can control an open approach early. A shorter-range mortar remains available at Uncommon.</em> |
| High Seraph Aurelia | Hero | 4 | Epic | A flying breakthrough threat with five HP and three Fate can force an HQ race. A flak screen backed by Barrage exploits both traits. |
| Lady Mira Solari | Hero | 3 | Epic | Four Fate and a larger hand suit a patient equipment deck. Multiple attachment orders are wasted without enough Tech.<br>Mira beat the average of other heroes on ordinary shuffles but fell behind them when the tested card started in hand. Look for a deck that benefits from the hand size and can afford to delay the equipment. |
| Legate Cassian Valerius | Hero | 3 | Rare | A siege leader with three Fate helps force a defended structure. Escort the approach against anti-armour guns. |
| Marshal Cassian Rook | Hero | 3 | Rare | A combined-arms leader with three Fate. Kestrel has better mobility and attack when the extra Resin is available. |
| Marshal Vane Kestrel | Hero | 4 | Rare | Three Fate, three move and access to tactical development support a combined attack. Protect against precision hits. |
| Aegis Drop-Pad FOB | Facility | 3 | Common | Useful when infantry need a reinforcement point beyond the main supply line. Less urgent with orbital deployment available. |
| Aegis Telemetry Spire | Facility | 2 | Uncommon → **Common** | Fixed radar protects one approach. A cheap scout drone can move its coverage as the line shifts.<br><em>Basic radar lets players see a stealth attack coming. The stationary four-hex post belongs among the accessible counters.</em> |
| Gilded Forward Keep | Facility | 3 | Uncommon | Five HP and three supply keep new troops close to the front. Siege weapons can turn the forward investment into a liability. |
| Imperial Tithe Derrick | Facility | 4 | Common | Gives reliable income from a safe resource node. A costly early loss if placed beyond the first defensive line. |
| Orbital Drop-Beacon Array | Facility | 3 | Rare → **Uncommon** | Extends orbital deployments to seven hexes and opens a second launch point. Needs pod units or a doctrine HQ to matter.<br><em>More launch range is useful only with suitable troops, visibility and weather. Keep specialist support below the headline threats.</em> |
| Orbital Targeting Silo | Facility | 2 | Rare | Repeat damage from six hexes is valuable when Juice is plentiful. Ground targets can buy time with smoke.<br>The pilots built it on 42 of 82 draws. Both lost ground in both tests. Count the turns with a clear target and spare Juice before paying three Alloy to set it up. |
| Solari War College | Facility | 2 | Uncommon → **Common** | A way to turn Resin into access to combat cards. Redundant with a deployed tactician or Sun-Gate Orbital Bastion.<br><em>Like its Riverine counterpart, the College unlocks paid tactic draws. Make that route into event decks accessible.</em> |
| Aegis Reactive Plating | Tech | 4 | Uncommon | Adds HP and defence while catching an unblocked critical. Ordinary hits can still wear the unit down. |
| Holtzman Field Harness | Tech | 3 | Rare | Two defence and one HP help a single important formation survive. Its Juice and Resin bill competes with a fresh deployment. |
| Orbital Drop Transponder | Tech | 4 | Rare | Improves attack, defence and survival while creating a mobile reinforcement point. Best on a unit that can hold forward supply. |
| Plasma Siege-Ram | Tech | 4 | Uncommon | Give a fast ground unit Siege and extra attack to surprise a structure or heavy tank. Requires a suitable host. |
| Seraph Jump-Pack Rig | Tech | 4 | Rare | Airlift and Flanker turn a ground threat into a mobile partner for a joint assault. Enemy anti-air becomes relevant immediately. |
| Solar Rangefinder Array | Tech | 4 | Common | Cheap precision pressure makes a ranged host dangerous to heroes and back rows. Lower value on an existing sniper. |
| Brass Phalanx Lock | Tactic | 3 | Common | Two post-roll dice using Alloy and Resin. Keep in mind that an outranged defender can improve blocks but still cannot return fire. |
| Orbital Firing Solution | Tactic | 4 | Uncommon | A fixed hit plus two dice with precision pressure is useful when defending out of range. Costs two Juice to keep available. |
| Orbital Targeting Lock | Tactic | 3 | Uncommon | Two more dice after the roll without paying Manpower. Offers less certainty than a direct strike. |
| Vow of the Sun-Gate | Tactic | 4 | Rare | Cancels an extra hit when defending out of reach and grants Fate. Close to return range and it loses the extra prevention. |
| Aegis Drop-Pod Podfall | Event | 3 | Uncommon | Three extra HP of infantry arrive before dice. Keep Alloy available and check the enemy counter window. |
| Aegis Signal Interdict | Event | 3 | Rare → **Common** | Stops an eligible opposing card while conserving Alloy. Less useful against a board made primarily of units.<br><em>This is the basic Solari counter. The version that also supplies Fate remains Uncommon.</em> |
| Helios Med-Canopy | Event | 5 | Uncommon → **Rare** | Prevent two hits and heal two HP on each wounded participant. Multi-unit fighting increases its swing far beyond the printed cancellation.<br><em>The effect protects and heals multiple participants at once. It shares the Rare slot with the comparable Riverine and Rusted responses.</em> |
| Imperial Shield Dome | Event | 4 | Common | A low-cost answer to a dangerous roll with an extra Fate for a reroll. Saves Juice for movement and aircraft. |
| Imperial Tithe Crate | Event | 4 | Common | Trade Juice for the Alloy to build a battery or add a die in combat. Weaker than the primary supply card when Manpower is scarce. |
| Orbital Munitions Drop | Event | 5 | Common | Converts one Juice into Manpower, Alloy and Resin. An efficient way to fund consecutive deployments or rescue a wounded unit.<br>The pilots used this third copy in all 96 opening tests. In Brass &amp; Velvet, replacing Orbital Targeting Lock with another delivery raised the chance of opening with supply from 18.8% to 34.5%. Both pilots gained wins, with a clearer result for the two-card upgrade. |
| Orbital Recall Beacon | Event | 4 | Rare → **Uncommon** | Smoke buys a turn against a long gun line. Extraction can preserve a key attacker but also protects the other side.<br><em>The same two defensive options as the other smoke and extraction events should be equally easy to craft.</em> |
| Orbital Recovery Rig | Event | 3 | Rare | Recover the strongest eligible unit for another deployment. With no target it returns the Alloy, adds Resin and draws a card. |
| Praetorian Drop-Pod | Event | 4 | Rare | Reinforce before dice with defensive infantry and a reusable range shield. The five-resource payment demands planning. |
| Solar Flare Mandate | Event | 4 | Epic | Three uncounterable dice make an important combat more reliable. They can still miss, so keep a second plan for the last HP. |
| Solar Ion Blackout | Event | 3 | Uncommon → **Common** | Temporarily shuts down opposing radar and pods. Activating it too early can also shut down your next deployment.<br><em>Let players prepare for radar or drop deployments without hunting a specialist card. The storm can also shut off their own tools.</em> |
| Solar Lance Strike | Event | 4 | Rare | Two fixed hits at any range can punish a distant attacker. Damage prevention can absorb them, so time it after other responses. |
| Solar Scrub Pulse | Event | 3 | Uncommon | Counter an eligible response and gain Fate. The cheaper basic counter is often enough when a reroll would change little. |

## 7th Riverine

| Card | Type | Rating | Rarity | Use and limitations |
| --- | --- | ---: | --- | --- |
| 7th Forward Delta Command | HQ | 4 | Rare | Keeps river benefits and adds radar against ambushes. Use it for uncertain matchups where information protects the first push. |
| Command Barge Mekong-4 | HQ | 3 | Rare | River landings can skip a whole approach for scouts. Enemy proximity, poor sight and dry maps deny the best destinations. |
| Firebase Saigon-9 | HQ | 3 | Rare | River crossings cost less movement and river fights get an extra die. On a dry route the other Riverine bases offer more. |
| 7th Jungle Riflemen | Unit | 3 | Common | Pair with armour or a helicopter to turn on Surge. A lone squad has little answer to fire from three hexes. |
| AC-130 Monsoon Spectre | Unit | 4 | Epic | Six HP on a fast aircraft with three-hex fire, cover removal and Barrage. Force it into an anti-air corridor before it can choose its fight.<br>In the normal games, the card was drawn 72 times, legal to deploy in seven and played in six. One more Alloy would have opened a deployment opportunity in 39 other games. Plan your supply before relying on this finisher. |
| AC-99 Monsoon Gunship | Unit | 5 | Epic | Four move, range three and Barrage let one sortie threaten armour, defenders and their HQ. Block the lane with flak before it launches. |
| Agent Amber Bomber | Unit | 4 | Rare | Fly past the line, strip canopy cover and punish armour with Barrage. Its three HP make a flak interception expensive. |
| AH-19 Viper Gunship | Unit | 4 | Uncommon | Four move can set up a joint attack from an unexpected angle. Screen likely routes with flak to deny the bonus. |
| Bridge-Buster Sappers | Unit | 3 | Uncommon | A hidden approach threatens structures with a surprise breach. Detection and long sight lines expose the squad before contact. |
| Bunker-Breach Sappers | Unit | 3 | Uncommon | Threaten a screened structure from one hex and bring a second force to trigger Flanker. Struggle on the approach under fire. |
| Canopy LRRP Patrol | Unit | 4 | Common | Three-hex fire and five recon expose targets for the gun line. Keep the two HP out of reach of aircraft.<br>Relative to the other units, both pilots gained when this copy started in hand and lost ground on ordinary deals. Use its recon to spot targets before the enemy takes the grove. |
| CH-88 Heavy Mule | Unit | 2 | Uncommon | A two-seat flying forward base can move a whole group into supply. One-hex weapons need an escort.<br>The pilots had a deployment opportunity on 56 of 77 draws but took it only five times. A deck that plans to exploit the two seats may get more from it than either AI did. |
| Delta Amtrac Carrier | Unit | 2 | Uncommon | Two cargo spaces and mobile spawning turn a supplied advance into a second front. The carrier itself must close to melee.<br>The pilots deployed it on 25 of 78 draws, and both lost ground against the other unit choices. Bring it when you can supply the carrier and make real use of both seats. |
| Delta Monitor Barge | Unit | 3 | Uncommon | Five HP buy time to assemble a mixed assault. Two move and two range leave it chasing faster aircraft. |
| Delta Pathfinders | Unit | 4 | Common | Forward deployment and three move let these troops claim a lane early. Two HP demand a follow-up force. |
| Dreadnought River Cruiser | Unit | 2 | Epic | A six-HP armoured anchor for combined attacks. Its short reach and steep Alloy demand leave room for a cheaper artillery response.<br>In the normal games only three of 69 draws gave a chance to deploy this copy. Try it with extra Alloy production and a plan for the approach. Otherwise it can sit in hand for an entire match. |
| Floating 155mm Battery | Unit | 3 | Rare | Five-hex fire punishes stationary formations and suppresses return fire. With only one move it needs a prepared firing position.<br>The pilots deployed it just 14 times in 69 draws. A prepared artillery position is still valuable, but a deck that needs to take the first grove quickly has better early uses for three Alloy. |
| M42 Monsoon Duster | Unit | 3 | Uncommon | A second source of air denial with a different resource mix. Range two still requires good placement against gunships. |
| OH-9 Loach Spotter | Unit | 4 | Uncommon | Four move and airborne radar find ambushes and spot targets for supporting guns. Ion storms disable the detection advantage. |
| PBR-14 River Patrol | Unit | 3 | Common | A quick second attacker that earns Resin on a successful assault. It must win first and has little defensive reach. |
| Quad-50 Duster Truck | Unit | 3 | Common | A common route blocker that punishes Airlift. Position it ahead of the objective so range-three aircraft cannot shoot for free.<br>The pilots could deploy this third copy in 57 games but did so in only four. Even counting all copies, the unit appeared in play in just 13 of 96 games. Try a smaller number as cover against a known air threat. |
| Valkyrie-77 Airlift VTOL | Unit | 4 | Uncommon | Ferry one ground piece over a screen and keep it supplied on arrival. Flak can cut off the flight path.<br>Across both decks the pilots deployed this third copy in all 67 games where they had a legal opportunity. Giving up one seat saves one Manpower and one Alloy compared with the CH-88 Heavy Mule. |
| White-Smoke Mortar Team | Unit | 5 | Rare | Four-hex fire, Barrage and Suppress punish heavy formations before they can return fire. Close quickly or block the shot with smoke. |
| Zippo Clearing Team | Unit | 2 | Common | Cheap canopy removal makes a flank possible. Two HP and short reach make it a poor general-purpose attacker. |
| Zippo Siege Monitor | Unit | 3 | Rare | Heavy armour and Siege pressure an entrenched objective. Enemy Barrage bypasses the armour and exploits its slow movement. |
| Col. 'Smoke' Halvorsen | Hero | 4 | Rare | Three Fate and a flying supply source support a mixed assault. Keep clear of targeted assassination. |
| Maj. 'Iron' Kowalski | Hero | 3 | Rare | A mobile anti-air escort with Fate and joint-attack upside. For pure lane denial the common gun truck is easier to field. |
| Maj. 'Thunder' MacAllister | Hero | 4 | Epic | A fast commander with Fate and two ways to activate Surge. Range two exposes him to a longer gun line. |
| Sgt. Mako Takahashi | Hero | 4 | Uncommon | A low-cost way to unlock tactics with precision fire. Keep him behind a screen to protect his three HP.<br>The pilots deployed Takahashi on 58 of 72 draws. Three-hex range plus tactic access for four resources earns the only Uncommon hero a place in more than a dedicated sniper deck. |
| Sgt. Minh 'Ghost' Nguyen | Hero | 3 | Rare | Precision fire from three hexes and spying threaten fragile leaders. Radar removes the extra punch of ambushing. |
| 155mm Jungle Mortar Pit | Facility | 3 | Uncommon | Turn spare Juice into repeated chip damage across six hexes. Smoke, airborne targets and pressure on the site limit the return. |
| Field Ordnance Depot | Facility | 1 | Uncommon → **Common** | Extra equipment orders pay off only with several attachments in hand and resources to spare. Most turns need another body.<br><em>A plain Lab only matters when a player can afford multiple attachments in a round. Keep the basic engine cheap to assemble.</em> |
| Field Pump Station | Facility | 4 | Common | A safe node funds several deployments over time. An exposed node may cost more to defend than it produces. |
| Hilltop Firebase Echo | Facility | 3 | Uncommon | A forward supply radius of three sustains a push and Barrage discourages armoured attackers. Needs a unit to reach the site first. |
| Jungle Warfare School | Facility | 2 | Uncommon → **Common** | Unlocks tactical development in long games. A tactician can provide the same access while fighting.<br><em>Access to tactic draws needs a building, an order and ongoing Resin. This is basic support for an event deck.</em> |
| LZ Bravo Chopper Pad | Facility | 3 | Common | An inexpensive forward deployment point shortens the trip for ground troops. A flying attack needs it much less. |
| Monsoon Heliport Deck | Facility | 2 | Rare → **Uncommon** | Repositions paid infantry and recon close to a forward base. Requires a clear landing and another card ready to deploy.<br><em>A heliport is a setup piece for transport and drop decks. Align it with the other airfields so those decks can come together early.</em> |
| Air-Cav Command Harness | Tech | 3 | Rare | Add flight and mixed-force pressure to a valuable ground unit. Costs scarce Juice and needs an army already deployed. |
| Flare &amp; Chaff Dispenser | Tech | 4 | Common | One Alloy and one Juice turn a vulnerable army into a sturdier flak screen. Especially effective on a unit that already outranges aircraft. |
| Monsoon Camo Netting | Tech | 3 | Uncommon | Protects an approach and sets up an ambush. Fresh camouflage spends this round's attack and radar can negate the bonus. |
| Phosphor Rounds Kit | Tech | 2 | Uncommon | Turn a mobile unit into a cover clearer. Under-Wing Napalm Racks give the same attack and canopy benefit for less Resin. |
| Twin-Flak Pintle Mount | Tech | 4 | Common | An attack and defence boost, an extra HP and flak turn an existing piece into an immediate air counter. |
| Under-Wing Napalm Racks | Tech | 3 | Uncommon | A low-cost way to add attack and strip terrain cover. Best on a fast unit that can reach a defended objective. |
| Danger Close Barrage | Tactic | 4 | Common | Two extra hits after the roll can finish a distant target without a second attack. Save Juice and watch for counters. |
| Low-Pass Rocket Run | Tactic | 4 | Rare | A guaranteed hit, extra dice and precision pressure make a strong finishing play. Keep two Juice in reserve. |
| Mad-Minute Firefight | Tactic | 3 | Common | A cheap post-roll second chance. Two dice may still miss when a guaranteed hit is needed. |
| Tree-Top Jink | Tactic | 4 | Common | Stops two hits after seeing the dice and preserves Manpower for redeployment. No healing for damage already dealt. |
| Category-5 Monsoon Squall | Event | 2 | Uncommon → **Common** | Ground an enemy air push for two rounds. Can strand your own aircraft, so it fits a ground-heavy counter deck.<br><em>Ground decks need a simple way to delay aircraft. A symmetric squall is especially costly for a faction with its own air wing.</em> |
| Door-Gunner Intercept | Event | 3 | Uncommon | Protect a critical combat play without spending Alloy. Has no value if the opponent never commits a response. |
| Hot-LZ Air-Cav Drop | Event | 3 | Rare | A three-HP reinforcement can swing the front line before dice. Keep the Manpower available instead of deploying everything early. |
| Huey Slick Insertion | Event | 2 | Uncommon | Adds an emergency two-HP front line. Hot-LZ Air-Cav Drop summons a Fireteam with one more HP for the same resources and timing.<br>It gained wins against the broader event pool. Use it if you need another reinforcement after three copies of Hot-LZ or have just four deck points left. |
| Medevac Dust-Off | Event | 5 | Uncommon → **Rare** | Cancels two hits and heals damage already taken. It can save an entire veteran formation for very little outlay.<br>The rescue cards traded places across pilots. Neural gained six wins over Smoke and the heuristic lost three. Choose Dust-Off if keeping the enemy’s casualties matters.<br><em>Cancelling hits and healing the entire formation in one response can reverse a battle. Single-purpose defensive plays remain accessible.</em> |
| Miracle Dust-Off Rescue | Event | 3 | Rare | Recover a fallen hero for a second deployment. With no target it gives Alloy, Resin and a draw instead. |
| PBR Munitions Run | Event | 5 | Common → **Uncommon** | Swaps one Manpower for aircraft fuel, Alloy and a replacement card. Extremely efficient when Manpower is already covered.<br><em>Replacing itself while supplying fuel makes this a particularly good second drop. Sling-Load Supply Drop remains the standard Common.</em> |
| Pop Yellow Smoke | Event | 4 | Uncommon | Buy time by obscuring a firing lane or extract after a bad roll. Extraction also saves the enemy. |
| River Crane Recovery | Event | 2 | Uncommon | Recover a lost vehicle or another high-stat unit. If recovery fails, the Alloy refund and extra draw soften the cost.<br>This copy reached play on just 10 of 77 ordinary draws. Even starting in hand, it was used only 19 times in 96 games. Save the slot for decks expecting an early vehicle loss. |
| Rolling Napalm Strike | Event | 3 | Rare | Two reliable hits in either combat window finish damaged units. Danger Close Barrage is cheaper when the post-roll window is enough.<br>The pilots used it on 49 of 69 draws. Keep it for the option to strike before dice. |
| Rolling Thunder Wall | Event | 2 | Rare | Strip cover before the roll and add two dice. Less dependable than guaranteed post-roll hits against exposed troops.<br>Both pilots lost ground against the wider range of choices in both tests. Save it for troops that depend on cover. On open ground consider the guaranteed damage of Danger Close Barrage. |
| Sling-Load Supply Drop | Event | 5 | Common | Convert spare Alloy into two Manpower and Juice, or add a die in combat. Helps put a second threat on the board early. |
| Wild Weasel ECM Jam | Event | 3 | Uncommon → **Common** | Answers a decisive enemy play with no Manpower cost. A poor draw when the opponent spends on bodies alone.<br><em>Give Riverine an inexpensive cancellation option that leaves Manpower for its troops. Different resource mixes still have a second choice.</em> |

## Mycelial Choir

| Card | Type | Rating | Rarity | Use and limitations |
| --- | --- | ---: | --- | --- |
| Abyssal Spore Heart | HQ | 4 | Rare | Supplied allies holding canopy or spores recover HP at upkeep. Fight on open ground or break the supply chain.<br>The pilots won 169 of 240 games with the Heart. It led on three of five deck plans and tied for first on a fourth. Keep troops in supply to take advantage of the healing. |
| Canopy Overmind Nexus | HQ | 3 | Rare | Radar and higher recon protect vulnerable batteries from ambushes. Ion storms open a temporary blind spot.<br>The same five decks won 156 of 240 games under the Nexus and 169 with the Spore Heart. Prefer the Nexus if your opponent relies on hidden units and you can protect the approach it covers. |
| The Mother Frond | HQ | 3 | Rare | Regenerates under supply and refunds Resin on the first paid attachment. A small advantage for a deck with early equipment. |
| Ancient Canopy Titan | Unit | 3 | Epic | Seven regenerating HP are formidable on a short approach. A long walk against Barrage exposes its armour and ties up resources. |
| Bile-Pod Lobbers | Unit | 3 | Common | Four-hex reach creates a cheap stationary threat. Two HP and one move make it easy to overrun if unsupported. |
| Blight-Sac Detonator | Unit | 3 | Common | Threatens damage even on death and rewards a successful advance. Poor reach makes it most useful in a contested choke. |
| Canopy Spine-Flak | Unit | 5 | Uncommon → **Common** | A range-three regenerating flak unit meets a gunship at its own reach. Artillery beyond three hexes can dislodge it.<br>The Common screen won 136 times, compared with 131 for the Watcher and 129 for the Half-Track on the same 240 cases. That is close enough to start with this card and save Rare shards.<br><em>This gives the Choir a native Common anti-air unit. A regenerating screen is powerful, and it needs to be obtainable before specialist aircraft dominate.</em> |
| Choir Blight-Mortar | Unit | 3 | Rare → **Uncommon** | The fourth HP can save this battery from a three-damage hit. The Lobber has the same reach, more attack and better mobility for fewer resources.<br>I undervalued a second route to range five. The Neural pilot won 77 games with this and 78 with the Lobber, and both pilots could field it. The extra HP suits a fixed firing position when you have enough Juice and Resin.<br><em>One more HP comes with slower movement, lower attack and heavier field costs. Let it serve as the accessible long gun.</em> |
| Chrysalis Brood-Hulk | Unit | 3 | Uncommon | Mobile spawning and two seats sustain a forward group. Hard to justify if the lane is already covered by a base. |
| Coral-Shell Brute | Unit | 3 | Uncommon | Armour and regeneration punish repeated small attacks. Siege and Barrage can convert that armour into a liability. |
| Hollow-Back Stalker | Unit | 3 | Uncommon | Uses spore terrain to launch a concealed rush and reclaim territory. Close range makes the approach risky outside cover. |
| Lantern Spore-Swarm | Unit | 4 | Common | Airborne radar without a Manpower cost leaves resources for a serious attacker. Keep it clear of anti-air weapons.<br>Both decks gained against other units in normal play. This Common can reveal an approach without competing for Manpower with the unit that will hold it. |
| Lantern-Moth Scouts | Unit | 5 | Common → **Uncommon** | Inexpensive flight, five recon and high stealth let it spot, screen and claim terrain. Radar and cheap flak punish a lone scout.<br><em>Two copies are in the starting collection. Stealth, reach and scouting in one cheap flier justify making the third copy less routine.</em> |
| Manta Spore-Glider | Unit | 4 | Rare | Air mobility with four HP, healing and a death trigger lets it contest a lane repeatedly. An expensive target for flak. |
| Mist-Fang Ambushers | Unit | 3 | Uncommon | Combines a hidden approach with healing after the attack. Radar and focus fire counter both advantages. |
| Mycelial Leviathan | Unit | 3 | Epic | Breakthrough and healing make a sustained assault dangerous once it arrives. Four Resin and melee reach give defenders time to reposition. |
| Mycelial Sovereign | Unit | 4 | Epic | Deploy and sustain an entire forward group with three cargo spaces and a supply radius of two. Five Resin makes early removal punishing. |
| Needle-Spire Watcher | Unit | 4 | Uncommon → **Rare** | Four HP, range three, Suppress and flak shut down both air and mixed attacks. A longer gun line can force it to move.<br>The Watcher provided the most wins for the heuristic pilot and the fewest for Neural among the three screens. Choose it for Suppress or the tougher body. The cheaper Spine-Flak already provides the long-range air defence.<br><em>Four HP, anti-air and Suppress let this screen hold a lane against several types of attack. The simpler dedicated flak piece moves to Common.</em> |
| Resin-Needle Swarm | Unit | 4 | Rare | A flying sniper with range three can threaten back-row pieces and heroes. Screen the valuable target with flak at equal range. |
| Root-Tunneled Sappers | Unit | 4 | Uncommon | An efficient siege body that can reclaim an objective after winning. Keep a screening force between it and the structure. |
| Sap-Leech Raiders | Unit | 3 | Uncommon | Can recover and earn Resin across repeated successful assaults. Gives little back in a static ranged contest. |
| Spore-Pod Lobber | Unit | 5 | Uncommon → **Rare** | Four attack at range five for just one Manpower, one Juice and two Resin. Its fragile position needs protection from flanking or airborne troops.<br>The Lobber turned 23 losses into wins compared with the Blight-Mortar, at a cost of 15 wins going the other way. Its resource savings and second hex of movement give it the edge. The Neural pilot gained just one win in 120.<br><em>Five-hex Barrage, four attack and two movement make an unusually efficient threat. The slower Blight-Mortar stays available at a lower rarity.</em> |
| Strangler Siege-Beast | Unit | 3 | Rare | Bypasses a screen and cracks structures if it reaches them. Three Manpower can delay the escort it needs. |
| Symbiote Striders | Unit | 3 | Common | A cheap regenerating body for holding ground. Cut its supply or concentrate damage to prevent recovery. |
| Vine-Runner Pack | Unit | 4 | Common | One Manpower and one Resin buy three move and a joint-attack trigger. Send a second army or the fragile pack loses its advantage. |
| Cantor Olea-7 | Hero | 3 | Rare | Three Fate, healing and extra equipment orders suit a durable formation. Less attractive when the deck carries little Tech. |
| Dr. Silas Veridian | Hero | 3 | Rare | A low-Manpower scientist with two Fate. The same equipment support is available from a lab that can find the upgrade too.<br>The pilots deployed Silas on 84 of 89 draws. Regeneration helps hold a grove while you look for Tech. The cost of three Resin limits the decks that can do this early. |
| Matriarch Nyx-Spore | Hero | 4 | Epic | Six regenerating HP, ambush pressure and three Fate can carry an assault. Radar and a clear firing lane limit the approach. |
| Matriarch Vespera-9 | Hero | 3 | Rare | A five-HP mobile spawn with Fate and a volatile death. Low attack and reach make it dependent on passengers. |
| The Pale Tendril | Hero | 3 | Epic | Three movement and breakthrough help finish a screened structure. Save the four Resin for a turn that can actually reach it. |
| Bioluminescent Spore-Cannon | Facility | 3 | Rare | Bombard ground troops while regeneration preserves the structure. Smoke or aircraft reduce its value and it needs Juice every shot. |
| Chrysalis Vat | Facility | 3 | Uncommon | Finds a Tech when built and unlocks repeat attachments. A poor investment if the deck has already drawn its upgrades. |
| Germination Pod-Node | Facility | 3 | Common | A cheap way to keep regeneration online farther forward. Three HP leave it vulnerable to a concentrated siege. |
| Mycelial Root-Tap Shrine | Facility | 3 | Uncommon | A persistent Resin income source in a faction that spends it quickly. Needs several upkeeps to repay the initial cost. |
| Mycorrhizal Sensor Web | Facility | 4 | Uncommon | Extends radar from a forward spore hex and repairs while supplied. Needs a unit to establish the advanced site.<br>The Web beat the other facilities in both test decks under a normal shuffle. Place it far enough forward to reveal the approach while a friendly unit can still defend it. |
| Spore Spire Nest | Facility | 3 | Uncommon | Five HP and regeneration make it a strong forward anchor. It takes an advance and a sizable initial payment to establish. |
| Symbiont Tap-Root | Facility | 4 | Common | Extra yield plus regeneration makes a safe node hard to contest. Early occupation still costs two Manpower. |
| Amber Adrenal Sac | Tech | 3 | Uncommon | Adds a little durability and lets a fast attacker threaten a screened HQ. Lower priority when fighting away from structures. |
| Canopy Thorn-Web | Tech | 3 | Rare | Adds Suppress and anti-air to an existing long-range threat. Keep a suitable carrier alive to exploit both effects.<br>On a normal shuffle it trailed other attachments under both pilots. The extra abilities need a suitable unit already on the board. For immediate air defence, try the Common Spine-Flak first. |
| Living Chitin Graft | Tech | 4 | Uncommon | Extra HP, healing and a repeatable shield help cross a firing lane. A close attacker bypasses the range shield. |
| Living Coral Graft | Tech | 4 | Common | Two Resin buy two HP, defence and regeneration. Excellent on a unit without native healing, especially while supplied. |
| Symbiont Brood-Crown | Tech | 3 | Rare | Creates a mobile spawn and adds sustain to a chosen army. Needs spare troops to use the new capacity. |
| Volatile Blight-Glands | Tech | 3 | Common | Attack and HP help win the first fight. The death trigger still extracts a price when the formation falls. |
| Canopy Hunt Resonance | Tactic | 3 | Rare | Adds dice and a guaranteed cancellation after seeing the roll. Costs more than taking the pre-combat risk with Mire. |
| Choir Frenzy Pulse | Tactic | 3 | Common | A cheap way to retry a weak attack or defence. Competes with units for the same Manpower. |
| Hallucinogenic Mist | Tactic | 4 | Common | Cheap protection after the roll, especially on spore defence. Symbiotic Knit also heals and is usually better away from spores.<br>Cancelling hits for two Resin leaves Manpower and Alloy for the next deployment. The pilots used it on 82 of 91 draws. Start here for a spore defence, especially before spending shards on other answers. |
| Symbiotic Knit | Tactic | 4 | Common | For two Resin, prevent two hits and heal multiple wounded units. The save is particularly efficient after earlier skirmishes. |
| Amber Monsoon Bloom | Event | 2 | Uncommon | A burst of income when several collectors are active. Check the enemy node count first because they share the bonus. |
| Caustic Blight Rupture | Event | 3 | Rare | A predictable two hits at any range can trade up when your side survives. Watch friendly damage in a close fight. |
| Choir Neural Static | Event | 3 | Rare → **Uncommon** | Two Resin answer an important enemy play. Spore-Cloud Disruption can do the same job with a different resource mix.<br><em>A resource-specific version of a straightforward counter. Paying only Resin has value, while the mixed-cost answer remains Common.</em> |
| Choir Spore-Revival | Event | 3 | Rare | Recover a lost leader, or take Alloy, Resin and a draw when there is no target. Redeployment can take another turn. |
| Cordyceps Rebirth | Event | 5 | Epic | A post-roll save that cancels damage, heals and creates a body. Keep a counter ready before committing to a close assault. |
| Flash Canopy Overgrowth | Event | 3 | Common | Create a canopy position and add dice in one combat. Defoliation can erase the cover benefit. |
| Luminous Sap Well | Event | 3 | Common | Turns spare Manpower into Resin or a larger combat heal. Saprophytic Surge is better at opening new deployment options. |
| Mycelial Necro-Bloom | Event | 4 | Rare | Take a strong unit from either discard and add regeneration. The unit still needs a deployment, so plan for a longer game. |
| Mycelial Spore Podfall | Event | 4 | Uncommon | Adds a fast regenerating recon body before combat. The extra mobility is valuable if it survives to advance. |
| Root-Pod Eruption | Event | 3 | Uncommon | Regenerating infantry can absorb an attack. Spore Podfall gives the same HP and a faster recon body for the same resources. |
| Rotting Canopy Mire | Event | 4 | Common | Adds two dice and cancels a hit for a modest payment. Commit before the roll and risk drawing a counter. |
| Saprophytic Surge | Event | 5 | Common | One Resin returns two Manpower and two Resin, enabling a second deployment without consuming the original supply. Fits many alliances.<br>Both pilots gained against other events in a normal shuffle. The net two Manpower and one Resin can pay for a second body straight away. Watch this alongside the neutral Supply Convoy when testing fast openings. |
| Spore-Cloud Disruption | Event | 4 | Uncommon → **Common** | A relatively easy way to stop a devastating event while saving Resin for production. Requires an eligible opposing play.<br><em>Let the Choir contest combat cards early in collection growth, even when Resin is needed for troops.</em> |

## Kuro-Noir

| Card | Type | Rating | Rarity | Use and limitations |
| --- | --- | ---: | --- | --- |
| Blue Note Riverbarge | HQ | 3 | Rare | A first-bribe refund makes an early enclave play cheaper. Without an accessible enclave its main advantage disappears. |
| Midnight Velvet Exchange | HQ | 4 | Rare | Radar protects the approach while bribe discounts improve neutral recruitment. The radar loses value against straight ground assaults. |
| Velvet Syndicate Spire | HQ | 3 | Rare | A free first covert order each round rewards active spies. The five-HP base is vulnerable to a fast structure attack. |
| Black-Chrome Interceptor | Unit | 4 | Uncommon | Stealth and a fast flanking approach support coordinated attacks. Detection removes the concealed strike bonus. |
| Black-Van Cell Carrier | Unit | 2 | Uncommon | Three move and a mobile reinforcement point let a passenger reach the front. The bribe benefit often duplicates the HQ. |
| Crimson Trench Enforcers | Unit | 3 | Common | Low-cost Suppress protects an attack and punishes a back row. Keep the two HP out of long-range exchanges. |
| Escrow Repo Squad | Unit | 3 | Uncommon | Four HP make these raiders more likely to survive and collect Resin. They still need another force to unlock the flanking bonus. |
| Midnight Syndicate Yacht | Unit | 4 | Epic | A three-seat flying forward base combines operational reach and Barrage. Ten resources in a single target make flak particularly punishing. |
| Midnight Wiretappers | Unit | 3 | Common | Three move and both spying and sabotage let one operative threaten several targets. Avoid direct fire with only two HP. |
| Neon Alley Runners | Unit | 2 | Common | Can pay back Resin on an easy win. Low defence and two HP leave little room for failure. |
| Neon Breacher Mech | Unit | 3 | Rare | Siege and breakthrough punish a screened structure. A three-Alloy melee threat is hard to support in this faction. |
| Neon Stinger Trike | Unit | 3 | Common | A common way to block overflight. Two HP and range two mean it needs cover against a proper gunship.<br>Both decks already carried two. The pilots deployed this third copy on 71 of 80 ordinary draws but lost ground. One or two can still cover the air lane next to a grove. |
| Nocturne Stealth Skiff | Unit | 3 | Uncommon | A flying ambusher can cross an occupied lane. The three-Juice price competes with other Kuro-Noir tricks. |
| Noir Optic Moth | Unit | 4 | Common | A flying spy with four recon and no Manpower cost can scout ahead of the real assault. Flak cuts off the safest route. |
| Obsidian Phantom Walker | Unit | 5 | Epic | Four-hex precision fire, five attack and breakthrough are dangerous even behind a screen. Break sight and rush the four HP. |
| Phantom ECM Gun-Truck | Unit | 4 | Uncommon | Radar and anti-air cover both infiltrators and fast flyers. Its two-hex gun and two-Alloy requirement leave an early coverage gap.<br>Both pilots gained ground against other units when this copy started in hand and lost ground on ordinary deals. Try to cover the first advance against infiltrators and aircraft. |
| Rain-Glass Marksman | Unit | 4 | Uncommon | One Manpower buys a three-hex sniper when Juice and Resin are available. Keep a screen in front of its two HP.<br>The pilots played even a third copy on 79 of 84 draws. It beat other units in both normal test decks, making it an efficient source of repeatable ranged pressure. |
| Raincoat Enforcers | Unit | 3 | Common | A low-cost way to activate a concealed attack. Radar coverage turns the opening strike into an ordinary exchange. |
| Signal-Ghost ECM Truck | Unit | 3 | Uncommon | Combines radar coverage and Suppress on a sturdy platform. Better at protecting a slow formation than chasing a distant shooter. |
| Thermite Vault-Breakers | Unit | 4 | Rare | Can disable a forward base and threaten structures or armour with Siege. Close the gap under smoke or stealth. |
| Velvet Debt Collectors | Unit | 3 | Uncommon | Joint assaults can pay back Resin after capturing a position. Modest speed makes the second angle harder to arrange. |
| Velvet Viper Assassins | Unit | 4 | Rare | Infiltration plus a three-hex sniper threat can punish an exposed back line immediately. Radar denies the insertion and the two HP are fragile.<br>Both decks already had two copies. With the third copy ready to deploy, Neural used it in 27 of 35 games and Heuristic in 13 of 40. Try one or two before committing to a full set. |
| Whisper-Rotor Skiff | Unit | 4 | Rare | Four flying movement lets it choose a soft angle for an ambush. Radar and flak together limit its options. |
| Zero-Hour Rail Walker | Unit | 4 | Epic | A five-attack sniper threatening four hexes can pick apart support units. Costly to replace if a quick flank reaches it. |
| Zero-Hour Wetwork Cell | Unit | 4 | Rare | Infiltrate behind the front to threaten a facility or a hero next round. The arrival spends covert orders and exposes the team. |
| Agent Rei 'Sax' Kuroda | Hero | 5 | Rare | Five recon, precision fire and a choice of covert actions reward positioning. Keep outside return range because she has just three HP.<br>Rei can threaten a hero from two hexes away while spotting for longer guns. In 19 early Kuro-Noir decks, replacing Rei with an owned alternative cost 96 Neural wins and 76 Heuristic wins in 1,216 games per pilot. Brass &amp; Velvet includes a free copy. |
| Fixer Jin 'Glass' Sato | Hero | 3 | Rare | Tactical development and sabotage in one mobile piece support flexible play. A high resource bill for only three HP. |
| Lady Velvet Kurosawa | Hero | 3 | Epic | A long list of covert and precision tools can dominate a hero-heavy fight. Nine resources make late arrival a real risk.<br>Most of the apparent advantage disappeared when the comparison was restricted to other heroes. For an early sniper, check the free Agent Rei before committing to this nine-resource deployment. |
| The Velvet Broker | Hero | 3 | Epic | Five Fate, tactical access and a larger hand enable a reaction-heavy deck. The bribe discount overlaps the native HQ. |
| Vex 'Dead-Drop' Lin | Hero | 3 | Rare | Four Fate and sabotage support a mobile joint attack. Focused fire can eliminate the three HP before Pillage pays off.<br>Lin helped when the alternatives included ordinary support cards. Against other heroes Lin gave up ground under both pilots in the normal shuffle. Bring a second army to activate Flanker. |
| Alleyway Safehouse FOB | Facility | 3 | Common | Establish forward supply using only one Manpower. Protect the single defence die from a raiding unit. |
| Black-Market Smuggler Dock | Facility | 4 | Common | A steady resource advantage on a protected node. Costs only one Manpower, leaving room for an operative to protect it. |
| Blue Note Contraband Exchange | Facility | 2 | Uncommon → **Common** | Fixes a bad resource mix during a long game. A two-for-one trade cannot support repeated expensive deployments efficiently.<br><em>Bring the basic two-for-one exchange into line with its neutral equivalent. It takes several turns to justify the initial expense.</em> |
| Neon Listening Post | Facility | 3 | Uncommon → **Common** | Six recon with radar can secure a major approach against ambushes. Place carefully as the surveillance cannot follow a push.<br><em>A stationary radar post gives Kuro-Noir an affordable response to hidden flanks. Deploying and defending it already takes effort.</em> |
| Rooftop Rail-Battery | Facility | 3 | Rare | Spend Juice on six-hex bombardment to force a ground formation out of cover. Aircraft bypass the indirect attack. |
| Safehouse Mirage | Facility | 2 | Uncommon | Extends supply by three and supports forward deployment. Its bribe discount overlaps native command and the build costs six resources. |
| Underground Synth-Den | Facility | 2 | Uncommon | Can find an attachment when your hand has none. The repeat equipment benefit needs a substantial Tech package. |
| Ceramic Suppressor Kit | Tech | 3 | Common | A cheap attack boost with Stealth and Sniper adds precision to an existing long-range unit. Duplicating Sniper adds little.<br>It trailed the other attachments on average under both pilots. The case for spending a slot is a unit that can exploit Sniper immediately, especially when Resin is tight. |
| Encrypted Bounty Ledger | Tech | 2 | Rare | Spy access and Pillage reward a successful raid. Choose a host that already has Stealth or it cannot spy. |
| Neon Mirage Emitter | Tech | 3 | Uncommon | A concealed attacker gets an ambush tool and protection against a sniper. The decoy will not trigger against ordinary gunfire. |
| Phantom Jam-Rig | Tech | 4 | Uncommon | Adds toughness, concealment and Suppress to a unit that wants to attack. Particularly valuable against a formation with a back row. |
| Syndicate Contract Signet | Tech | 3 | Rare | Gives a mobile unit assassination and Stealth to reach an enemy hero. The specialist order needs an exposed target. |
| Thermoptic Rain-Weave | Tech | 5 | Rare → **Epic** | Two resources grant attack, defence, HP, three Stealth and an ambush bonus. Radar blocks the ambush but leaves the raw upgrades intact.<br>The heuristic pilot won 39 of 120 with this attachment and 30 with the Suppressor. Neural was nearly level at 41 and 40. Prefer it on a unit that benefits from both protection and ambush.<br><em>A single order can make a unit harder to hit, harder to find and deadlier on its first strike. Keep the radar response at Common.</em> |
| Crossfire Setup | Tactic | 3 | Uncommon | Precision and a fixed hit threaten distant attackers. Bounty offers a second timing window and saves one Resin. |
| Loaded Dice Gambit | Tactic | 2 | Uncommon → **Common** | One prevented hit plus a reroll can save a commander. Paid Double-Cross stops two hits at the same price without relying on the reroll.<br><em>One prevented hit and a reroll make a modest defensive play. It should be as accessible as Paid Double-Cross.</em> |
| Paid Double-Cross | Tactic | 4 | Common | Two hits prevented after the roll can save an otherwise lost formation. Efficient enough to hold while deploying another threat. |
| Velvet Alibi | Tactic | 2 | Rare | Two temporary rerolls help when the dice miss. It cannot place smoke or remove an army from danger. |
| Back-Alley Hit Team | Event | 2 | Uncommon | Adds an emergency sniper to the fight. Shadow Cell Insertion brings more attack and needs less Juice. |
| Black-Market Dead Drop | Event | 5 | Common | One Alloy gives two Juice, Resin and the next card. Fuels a second play without spending Manpower or shrinking the hand. |
| Contract Kill Order | Event | 5 | Rare | For two Juice, add a fixed hit plus precision and dice in either window. Even an outranged defender can threaten a reply. |
| Dead Man's Switch | Event | 3 | Uncommon | Remove unspent enemy Fate and stop one hit when the opponent holds a reroll advantage. Use your own Fate first. |
| Dockside Contraband Drop | Event | 5 | Common → **Uncommon** | One Juice into Alloy, Resin and a replacement draw fixes two bottlenecks. Pair with Dead Drop to restore the Juice.<br><em>A second source of supply that draws a replacement can chain with Dead Drop. The primary resource converter stays Common.</em> |
| Fade Into Neon Rain | Event | 4 | Rare → **Uncommon** | Conceal the approach to a battery or extract a valuable operative after the dice. Extraction sacrifices the immediate attack too.<br><em>Smoke and extraction are essential ways to buy time against artillery. Match the equivalent mercenary tool.</em> |
| Hazard Bounty Payout | Event | 4 | Common | A cheap die can turn a successful attack or defence into Resin and another card. A failed combat gives no payout. |
| Holo-Double Decoy | Event | 3 | Common | Spend one Juice to save the final HP after a roll. One prevented hit is often too little against a battery. |
| Midnight Signal Cut | Event | 4 | Uncommon → **Common** | Counter an eligible card and inspect the enemy's remaining combat cards. Particularly useful before a second contested battle.<br><em>Give Kuro-Noir an affordable counter with its characteristic intelligence payoff. The second counter with a Fate bonus stays Uncommon.</em> |
| Neon Back-Alley Clinic | Event | 3 | Rare | Recover a valuable leader when one falls. The resource and draw fallback helps when the discard has no hero. |
| Shadow Cell Insertion | Event | 4 | Rare | Three attack and Sniper join before the roll. Relatively cheap for the damage it adds, though the squad is easy to remove. |
| Signal Spoof Hijack | Event | 4 | Epic | Taking an opposing card can reverse an entire combat. Needs the opponent to offer an eligible target while you hold four resources. |
| Zero-Day Override | Event | 4 | Uncommon | Stop a key response and gain a Fate without paying Manpower or Alloy. The opponent can bait it with a smaller play. |

## Rusted Chorus

| Card | Type | Rating | Rarity | Use and limitations |
| --- | --- | ---: | --- | --- |
| Iron-Slag Bastion Core | HQ | 4 | Rare | A repeating range shield buys time for reinforcements against a gun line. Add a close attacker to bypass Pavise. |
| Monolith Relay-01 | HQ | 3 | Rare | Free radar at the starting base helps against infiltration. The extra hand size already comes with a Rusted primary faction. |
| Scrap-Cathedral Kiln | HQ | 4 | Rare | Returns Alloy after fights that cost a permanent piece. Recurring income helps rebuild across a long contested front. |
| Aegis-Zero Behemoth | Unit | 5 | Epic | Combines six HP with breakthrough and armour-piercing fire. The short weapon reach gives opposing guns time to focus it down.<br>Four Alloy is a serious commitment, but this threat leaves Manpower for its escort. It beat the average unit choice in both decks under a normal shuffle. Answer with Barrage or keep it outside two hexes. |
| Amber Relay Walker | Unit | 3 | Common | A low-cost ground radar platform supports a battery. Less reach than the flying Seeker, but spends less Juice. |
| Arc-Static Suppressor | Unit | 4 | Uncommon | Range three, radar and Suppress protect artillery from ambushes and mixed assaults. It cannot block an overflight by itself. |
| Cathedral Forge-Titan | Unit | 3 | Epic | A heavy siege attacker that punishes its own destruction. Five Alloy and three Juice make it hard to field before the battle is decided. |
| Fabricator Assault Crawler | Unit | 3 | Uncommon | Reinforce a rolling push with two cargo spaces and armour. A four-Alloy cost and short weapon range make losses expensive. |
| Foundry Slag-Thrower | Unit | 3 | Uncommon | Cheap four-hex pressure with Volatile as a deterrent. One move and two HP leave it vulnerable to a quick counterattack. |
| Furnace-Chest Strider | Unit | 3 | Uncommon | Combines armour against small hits with a damage trigger when destroyed. A siege attacker still has an efficient trade. |
| Iron-Tread Crusher | Unit | 3 | Uncommon | Provides an armoured partner for a combined assault. Short reach makes it vulnerable to a prepared artillery line. |
| Mobile Assembly Hulk | Unit | 4 | Rare | A mobile assembly point with supply and two seats can build an entire forward group. Multiple Hulks share the adjacent deployment order. |
| Moss-Clad Sentinels | Unit | 3 | Common | Deploy a basic armoured body without spending Manpower. Siege and Barrage can punish its Heavy Armor. |
| Omega Telemetry Colossus | Unit | 5 | Epic | Six-hex reach, five attack, Suppress and Barrage force enemies to answer the firing position. One move makes smoke and fast flanks effective. |
| Quad-Flak Crawler | Unit | 4 | Uncommon | Radar and flak on a four-HP unit cover two forms of attack. Protect its short engagement radius with overlapping fire. |
| Riveted Shield-Frames | Unit | 3 | Common | A cheap formation shield can absorb two damage from a distant enemy. Close the gap or strip the plate with a small attack.<br>The pilots deployed it on 88 of 94 draws, yet it trailed other units in both test decks on a normal shuffle. Bring it against a known battery. In a close fight the plate can be worth nothing. |
| Rusted Hound-Drones | Unit | 4 | Common | Two Alloy buy a fast flanker that gets an extra move beside a forward base. Low HP make unsupported charges risky. |
| Salvage Lifter-Rig | Unit | 3 | Rare | Flying cargo support can bypass a ground screen and Pillage rewards winning. Uses three Juice in a faction with slow Juice income. |
| Sky-Sweeper Flak Tripod | Unit | 4 | Common | No Manpower cost makes this a flexible flak screen in mixed armies. Range-three aircraft can attack it from outside return range. |
| Slag-Charge Breacher | Unit | 4 | Rare | Four attack and Siege turn a successful approach into structure damage. Volatile makes even a losing close fight costly. |
| Sunken Rail Battery | Unit | 5 | Rare | A five-hex gun with four attack and Barrage needs no Manpower. Pressure its three HP with fast troops and obstruct sight. |
| Swarm-Hulk Drone Rig | Unit | 3 | Uncommon | Four recon and a moving supply radius support the front. Useful as a spotter, but it has no cargo capacity. |
| Telemetry Seeker Drones | Unit | 4 | Common | Five recon, radar and flight let a cheap drone direct a battery. Its two HP need protection from enemy air defence. |
| Terra-Clearer Heavy Mech | Unit | 3 | Uncommon | Push through cover and damage a structure behind a screen. Artillery can exploit the armour before it reaches melee. |
| Tunnel-Bore Siege Rig | Unit | 4 | Uncommon | Breakthrough and Siege together can finish an HQ through defenders. Needs protection during its melee approach. |
| Daemon-7 Archivist | Hero | 4 | Epic | Four Fate and extra equipment orders suit a Tech-heavy force. Enemy anti-armour fire and a lack of attachments reduce its impact.<br>The pilots deployed the Archivist on 85 of 90 draws. Paying no Manpower leaves room for another troop, even when there is no immediate second attachment to play. |
| Forgemaster Unit-44 | Hero | 3 | Rare | Brings Fate and a mobile reinforcement point to an assault on structures. Slow and limited to a single passenger.<br>The result against other heroes depended on the pilot. Keep the slow carrier on a supplied approach to a structure so a reinforcement has time to join the fight. |
| Prime Kiln Automaton | Hero | 3 | Epic | A durable commander that threatens screened structures. Expensive armour makes an inviting target for long-range Barrage. |
| Relay-Node Vex-09 | Hero | 4 | Rare | Combines radar, Fate and access to tactical development. Bringing all three into play costs a large share of an early turn.<br>Vex beat the average of the other heroes in both decks on a normal shuffle. If your HQ lacks radar, Vex provides detection and lets you develop tactics without drawing a College. |
| Unit-09 'Brass Mind' | Hero | 3 | Rare | Five recon, radar and Fate support a moving gun line. Its hand-size benefit is redundant in a Rusted primary deck.<br>The two pilots disagreed on this hero in ordinary play against other commanders. For a second faction that needs detection, three movement and no Manpower cost are good reasons to try it. |
| Auto-Siphon Pylon | Facility | 4 | Common | One Manpower, one Alloy and one Juice secure repeated node income. Keep a guard nearby to protect the investment. |
| Automated Doctrine Core | Facility | 3 | Uncommon | Find a tactical answer and waive the first Resin payment. A slow draw when the player needs a unit immediately. |
| Bastion Telemetry Tower | Facility | 4 | Uncommon | Five recon, radar and forward supply make a strong staging point. Siege forces can use the static site as a target. |
| Drop-Pylon Relay FOB | Facility | 4 | Common | Establishes a second deployment location and a starting point for Sortie. Fragile if the advancing army moves away.<br>The pilots built the second copy on 81 of 86 draws. Both decks gained ground against other facilities. An alternative route for reinforcements can outlast the first base. |
| Salvage Rail-Artillery Silo | Facility | 3 | Rare | Five HP help maintain a six-hex bombardment threat. Heavy Armor makes enemy siege specialists dangerous to the site. |
| Scrap-Barter Smelter | Facility | 2 | Uncommon → **Common** | Converts excess Alloy into other resources one trade at a time. High setup cost delays the first useful exchange.<br><em>The exchange fixes shortages one trade at a time. Keep the ordinary economy tool as accessible as other markets.</em> |
| Sub-Surface Fab Bay | Facility | 1 | Uncommon → **Common** | Allows repeated attachments but provides no equipment itself. Only worth a slot if the deck often holds two payable upgrades.<br><em>The basic extra-equipment facility offers no card draw. It is a building block for Tech decks.</em> |
| Arc-Overclock Dynamo | Tech | 4 | Uncommon | Suppress adds a way to activate Surge and limits return damage. Volatile makes an aggressive trade less costly. |
| Auto-Flak Turret Pod | Tech | 3 | Uncommon | Adds flak and three useful stat boosts to a ranged host. The payment can also buy a separate flak walker. |
| Foundry Impact Bore | Tech | 4 | Rare | Equips a mobile host to damage structures through a screen. Weak when applied to a unit that already has both keywords. |
| Hydraulic Breaker-Claw | Tech | 4 | Common | Give a mobile unit Siege to counter heavy armour or attack structures. One extra attack and defence improve its ordinary fights too. |
| Reactive Slag Plating | Tech | 4 | Common | Stops up to two damage once against attacks outside return range. The HP and defence remain useful after the plate breaks. |
| Welded Slag Bulkhead | Tech | 3 | Common | Two Alloy add defence, HP and armour. Avoid installing it in a firing lane covered by Siege or Barrage. |
| Bulkhead Lock-Down | Tactic | 3 | Common | Two extra dice paid in Alloy conserve scarce Juice. Can improve blocks at range but will not restore weapon return fire. |
| Field Rivet-Weld | Tactic | 5 | Uncommon → **Rare** | Two Alloy prevent two hits and heal two HP per wounded participant. Particularly efficient in a multi-unit formation.<br>The winner stayed the same in 239 of 240 comparisons with Slag-Weld. The extra healing matters most with several damaged units. Either card can cover the core defensive role.<br><em>Healing multiple units while preventing two hits belongs with the other mass rescue cards. Armour and simple protection stay Common.</em> |
| Reactor Redline | Tactic | 3 | Common | Adds two post-roll dice for one Alloy and Juice. Bulkhead Lock-Down is easier to use if Juice is the limiting resource.<br>The pilots used Reactor Redline on 73 of 90 ordinary draws. Both lost ground against the wider choice of cards in that slot. Try it when an extra two dice could finish the fight. |
| Targeting Overclock | Tactic | 3 | Common | Prevents one hit and rolls another die. Less effective than dedicated prevention when the unit must survive multiple hits. |
| Amber Static Squall | Event | 2 | Rare → **Common** | Disables drops and radar for two rounds. The high Juice cost and loss of friendly detection narrow the right timing.<br><em>A two-round answer to radar and forward drops is most useful when it can be added cheaply for a particular opponent.</em> |
| Boiler Overpressure | Event | 4 | Common | Two extra dice in either combat window can shape a close engagement. Wait for the roll when information is worth more than initiative. |
| Breach-Pod Scrapbots | Event | 3 | Uncommon | Adds a three-HP armoured reinforcement before dice. Check opposing siege and Barrage before adding that vulnerability. |
| Emergency Slag-Weld | Event | 4 | Rare | Protects a formation, heals existing wounds and reduces a structure's disable timer on defence. Especially useful against sabotage.<br>One additional win separated the two Rusted repair cards. Slag-Weld’s structure repair is worth considering in a deck that depends on an exposed facility. |
| Foundry Ingot Airdrop | Event | 4 | Common | One Juice gives two Alloy, with a combat heal and die available before rolls. Helps pay for armour when Manpower runs low. |
| Hardwired EMP Killswitch | Event | 3 | Uncommon | Adds two dice and erases unspent Fate on both sides. Particularly efficient after spending your own rerolls.<br>Both pilots lost ground against other events in a normal shuffle. Check who still has Fate to spend. If your own commander has the larger reserve, ordinary protection is a safer draw. |
| Iron Flak Curtain | Event | 3 | Rare → **Uncommon** | A counter paid entirely in Alloy protects a key response. It cancels a card and does not create an anti-air unit.<br><em>A counter paid entirely in Alloy fits specialised economies. It no longer consumes a Rare pull for a standard effect.</em> |
| Kiln Frame Reassembly | Event | 3 | Rare | Recycle a lost gun for a second deployment. Failed recovery still returns Alloy, adds Resin and draws another card. |
| Kiln Mortar Barrage | Event | 4 | Rare | Adds two fixed hits in either combat window. Can hit an attacker outside weapon reach, though blocks and wards still apply. |
| Scrap-Barge Airdrop | Event | 5 | Common | Two Manpower pay for three Alloy and two Juice, exactly enough to field the long gun. Weakens when a coalition needs Manpower for troops. |
| Slag-Pod Reinforcement | Event | 3 | Uncommon | Adds an armoured three-HP body before dice without consuming Manpower. Avoid reinforcing into an anti-armour bonus. |
| Static Cage Intercept | Event | 3 | Uncommon → **Common** | Counter an eligible response while conserving Alloy. The other native counter is better when Juice is scarce.<br><em>This straightforward counter gives Rusted a mixed-cost response while keeping its all-Alloy variant distinct.</em> |
| Thermite Core Vent | Event | 3 | Rare | Two uncounterable hits to both sides can finish a distant attacker. Keep enough defence or HP to survive the exchange yourself.<br>The pilots used it on only 37 of 94 draws. Against a formation that can survive both hits it can hand the enemy a favourable trade, even when the damage cannot be countered. |

## Mercenaries

| Card | Type | Rating | Rarity | Use and limitations |
| --- | --- | ---: | --- | --- |
| Charter Cargo Rotor | Unit | 3 | Rare → **Uncommon** | One flying cargo seat and mobile supply can bypass a difficult lane. An anti-air unit across the route can delay both pieces.<br><em>A mobile supply point with a single passenger slot enables movement decks in several factions. It still needs protection from flak.</em> |
| Charter Rifle Company | Unit | 4 | Common | Only Manpower is needed to field a mixed-force partner. Particularly useful when the other units compete for Alloy or Juice. |
| Contract MANPADS Squad | Unit | 3 | Common | Cheap air denial available to every deck. Two HP make it easier to clear than the rig. |
| Contract Siege Sappers | Unit | 4 | Common | Three attack and Siege for two Manpower and an Alloy. Every faction can pressure a structure if the squad survives the approach. |
| Delta Contract Infantry | Unit | 3 | Common | An inexpensive partner in a joint attack. Requires a second formation to arrive on time. |
| Free-Port Trail Scouts | Unit | 3 | Common | Two resources buy early vision and an objective runner. One attack and low HP make direct combat a poor use. |
| Freelance Flak Half-Track | Unit | 4 | Common | A universal anti-air screen that costs just one Manpower. Overlap its two-hex coverage with a longer-range attacker.<br>The Half-Track finished within seven wins of the Choir specialist over 240 cases. Its wider availability matters when you need to guard a route without changing coalition. |
| Hired 81mm Mortar Crew | Unit | 4 | Uncommon | Four-hex Suppress gives every faction reach and limits weapon retaliation. Lacks the armour-breaking benefit of Barrage. |
| Hired Demolition Crawler | Unit | 3 | Uncommon | Siege and breakthrough give any faction a route through structure defenders. A slow melee approach exposes it to repeated fire. |
| Hired Rotor-Skiff | Unit | 3 | Uncommon | A flying raider that rewards a successful assault with Resin. Native specialists offer better reach in a prepared air deck. |
| Long-Shot Contract Pair | Unit | 4 | Uncommon | Four-hex precision fire plus an ambush bonus let a coalition threaten back rows. Radar and fast movement weaken its position. |
| Monsoon Outrider Bikes | Unit | 4 | Common | Four move can complete a joint assault from an unexpected direction. Two HP make an unsupported raid risky. |
| Orbital Freelance Commandos | Unit | 4 | Rare | Land a four-HP flanker near a contested objective and coordinate a joint attack. Deny landing sight or use an ion storm. |
| Surplus Armored Carrier | Unit | 3 | Uncommon | Five HP support a mobile reinforcement point in any coalition. Only one cargo slot and melee reach constrain its use. |
| Surplus Ironclad Tank | Unit | 3 | Uncommon | A general five-HP anchor with range two. Avoid deploying it into an artillery or siege lane. |
| Brig. Harlan Kane | Hero | 4 | Rare | Adds tactical development and a mixed-force bonus to a conventional deck. Less useful with an existing College or doctrine HQ.<br>Both pilots gained wins against other heroes in normal play. The advantage came from one of the two decks. Two Manpower and one of each other resource buy a four-HP commander who can bring tactics into any faction. |
| Capt. Rook Vance | Hero | 4 | Rare | Three movement, three Fate and Flanker suit a coordinated assault. A solo attack misses the extra dice.<br>The pilots deployed Vance on 68 of 80 ordinary draws. A mobile commander is a useful choice when the alliance needs a second army to join an attack. |
| Sable 'Fox' Morales | Hero | 3 | Rare | A way to add covert options and sabotage to any list. Three HP and low defence require a safe approach. |
| Charter Landing Strip | Facility | 3 | Rare → **Uncommon** | A second launch point for pods with a short infantry airbridge. Requires clear landing space and available infantry in hand.<br><em>Longer drops require other cards and a clear weather window. A support facility for that plan should be easier to collect.</em> |
| Free-Port Smuggler Market | Facility | 3 | Common | Trades surplus resources for a missing one in coalition decks. Takes time to repay and cannot fix several shortages at once.<br>Both pilots built it frequently, a combined 82 times in 90 draws. It beat other facilities in one test deck and trailed in the other. Look for a recurring surplus before using either free copy. |
| Freelance Listening Relay | Facility | 4 | Uncommon | Pulse Scan extends radar sight on construction. It can reveal an approach for an immediate attack before reverting to normal range. |
| Modular Field Outpost | Facility | 3 | Common | Grants forward deployment to any faction. Useful in a resource mix that can spare Alloy more easily than Manpower. |
| Contract Recon Optics | Tech | 4 | Uncommon | Precision and extra recon make a long-range host more dangerous to heroes. Adds less to an existing sniper. |
| Mercenary Salvage Harness | Tech | 4 | Common | Three modest stat gains help an active unit survive a raid and Pillage rewards winning. Efficient on a fast attacker.<br>Neural won two more games with the Harness than with Rain-Weave, while the heuristic pilot won ten fewer. The Harness is a practical choice when a coalition has no access to Kuro-Noir equipment. |
| Surplus Composite Armor | Tech | 3 | Common | Two Alloy buy defence and two HP with no new armour vulnerability. A cheap way to keep an important piece alive.<br>The armour trailed other upgrades in ordinary play under both pilots. It works best when the extra HP protects an expensive weapon. Check what else you could deploy with two Alloy. |
| Hazard-Pay Overdrive | Tactic | 3 | Common | Two more post-roll dice without spending Juice or Resin. Best when the deck can spare Manpower after deployment.<br>When this copy started in hand the decks trailed those with other tactics on average. Keep it as a reserve for decks that often finish deployment with one Manpower and one Alloy left. |
| Contract Smoke Extraction | Event | 4 | Uncommon | Every faction can buy a turn against distant guns or extract after the roll. Extraction also protects the opposing force.<br>The decks with Smoke won 18 games that the Dust-Off decks lost and lost 21 that Dust-Off won. Its additional use during Operations makes Smoke useful before the first attack. |
| Freelance Signal Scrambler | Event | 3 | Uncommon | An eligible hostile response can be stopped in any faction. Native counters are often cheaper when their resource mix fits. |
| Freelance Supply Convoy | Event | 5 | Common | Every faction can turn one Resin into Manpower, Alloy and Juice. A low-cost way to unlock another play even with an awkward hand.<br>The pilots played this copy on all 91 draws in 96 ordinary games. This Common can help any faction pay for a mixed deployment. Try it alongside Sling-Load Supply Drop in 7th Air-Cav. |
| Hired Drop-Squad | Event | 3 | Uncommon | Bring in a three-HP infantry body with Combined Arms before a roll. Needs a partner of a different subtype to earn the bonus. |

## Coalition Gold

| Card | Type | Rating | Rarity | Use and limitations |
| --- | --- | ---: | --- | --- |
| Black-Ops Night Stalker<br>Riverine + Kuro-Noir | Unit | 4 | Rare | Flying recon, high Stealth and spying reveal information while threatening an ambush. Radar-backed flak is a direct answer. |
| Canopy Ghost Rangers<br>Riverine + Mycelial | Unit | 4 | Rare | Three move, a concealed strike and Flanker reward a coordinated rush. Radar and open lanes expose the melee approach. |
| Chrono-Brass Siege Walker<br>Solari + Rusted | Unit | 4 | Rare | A siege walker with five HP and Barrage can break heavy defenders. It must reach range two and is vulnerable to the same armour counters. |
| Ghost-Signal Drone Rig<br>Kuro-Noir + Rusted | Unit | 4 | Rare | Fast mobile radar, Suppress and sabotage contest a forward base without spending Manpower. Three Juice competes with other operations. |
| Gilded Symbiote Paladin<br>Solari + Mycelial | Unit | 3 | Rare | Five regenerating HP and breakthrough make a stubborn melee attacker. A gun line with Barrage can dismantle its armour on approach. |
| Imperial Syndicate Envoy<br>Solari + Kuro-Noir | Unit | 4 | Rare | Three-hex precision fire and tactical development give the alliance flexible support. Bribe discounts may overlap its HQ. |
| Orbital Air-Cav Gunship<br>Solari + Riverine | Unit | 4 | Rare | A flying pod unit can join a mixed assault from well beyond the front. Deny the landing or intercept the follow-up flight with flak. |
| Overgrown Foundry Hulk<br>Mycelial + Rusted | Unit | 3 | Rare | Regenerating armour and two mobile spawn seats sustain an occupied lane. The short reach needs ranged support. |
| Scrap-Rotor Flak Barge<br>Riverine + Rusted | Unit | 4 | Rare | A durable five-HP anti-air escort rewards mixed formations. Keep it away from a longer-ranged armour breaker. |
| Venom-Mist Assassin<br>Mycelial + Kuro-Noir | Unit | 4 | Rare | Five Stealth and assassination put pressure on key heroes. Detection can expose the approach and the unit lacks forward insertion. |
| Arch-Forgewright Olea-7<br>Mycelial + Rusted | Hero | 4 | Rare → **Epic** | A resilient equipment commander for a formation with several upgrades. Anti-armour fire can bypass the key defensive trait.<br>Olea reached play in all 96 opening tests. The advantage over other heroes was strongest in that test and disappeared on ordinary shuffles. Five HP and regeneration help this hero hold an early position.<br><em>A unique coalition leader for equipment decks, with armour, regeneration and extra Tech orders in one slot. Plain Labs stay easy to obtain.</em> |
| Broker Hex-04<br>Kuro-Noir + Rusted | Hero | 4 | Rare → **Epic** | Radar, tactical development and sabotage offer different ways to contest a fortified lane. Few of them matter in an immediate damage race.<br><em>The coalition commander combines sabotage, detection and tactic access. One copy completes the playable set, and common radar is available separately.</em> |
| Col. Rowan 'Mossback' Shaw<br>Riverine + Mycelial | Hero | 3 | Rare → **Epic** | Five regenerating HP support a prolonged advance and spore conversion. Radar removes the ambush advantage.<br><em>This unique leader unites ambush, regeneration and spore recovery. The regular infiltrators still support a cheaper version of the plan.</em> |
| Inquisitor Rei-Valerius<br>Solari + Kuro-Noir | Hero | 4 | Rare → **Epic** | A ranged sniper and covert specialist in one slot. Move closer for assassination only when the four HP can survive a reply.<br>Both pilots gained wins in both tests against the full range of alternatives. The advantage shrank when compared with other heroes. Choose this hero when you expect to use the covert tools as well as the three-hex gun.<br><em>One coalition leader can spy, snipe and assassinate. The three roles make the card distinctive even when one of them is difficult to use.</em> |
| Wing-Marshal Vance-Sterling<br>Solari + Riverine | Hero | 4 | Rare → **Epic** | A flying commander can drop into a mixed attack and bring three Fate. The landing depends on vision and an open weather window.<br><em>A single-copy commander who can drop into a joint attack belongs with the other signature coalition leaders. Regular airlift remains widely available.</em> |
| Flak-Barge Broadside<br>Riverine + Rusted | Event | 4 | Rare | Strip canopy cover and add three dice before the roll. The terrain change helps subsequent attacks on the same hex. |
| Midnight Chopper Extraction<br>Riverine + Kuro-Noir | Event | 5 | Rare → **Epic** | After dice, cancel up to three hits at long range and heal every wounded participant. Keeps the formation in battle despite the extraction name.<br><em>The third hit it can stop against distant guns puts this above an ordinary team heal. Common flak remains the first line of defence.</em> |
| Neural Velvet Hijack<br>Mycelial + Kuro-Noir | Event | 5 | Rare → **Epic** | Steal an eligible play for one Juice and two Resin. A decisive reversal against combat-heavy decks, with little to steal in a quiet game.<br><em>An outright transfer of control is a much larger reversal than cancelling a play. Both constituent factions retain cheap cancellation.</em> |
| Orbital Slag Hammer<br>Solari + Rusted | Event | 5 | Rare → **Epic** | Three fixed hits at any range on a card immune to counters. A ward or enough blocks can still absorb them.<br><em>Uncounterable damage across any distance can decide a battle through a protected stack. Its impact warrants the least frequent slot.</em> |
| Solar Spore Convergence<br>Solari + Mycelial | Event | 3 | Rare | Put a regenerating armoured body into a contested combat. Five resources are a large commitment before seeing the dice. |
