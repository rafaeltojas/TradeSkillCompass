# TradeSkill Compass

TradeSkill Compass plans profession leveling in World of Warcraft: Forever 1.60.1. It covers Alchemy, Blacksmithing, Cooking, Enchanting, Engineering, First Aid, Leatherworking and Tailoring.

Open the addon from the minimap, next to the Auction House, or with `/tscompass`. Pick a profession, start skill and target. Visit an auctioneer and press **Scan All** to find listed items. With the Auction House open, press **Calculate route** to check quantities at each price for the selected range. **Stop price check** uses the tiers received so far. Completed scans are shared by characters on the same realm and faction. Use **Net cost** to account for vendor resale or **Upfront** to plan your initial spend.

With Compass as the source, **Scan Tailoring** (or the selected profession) looks up that profession’s materials, recipe books and specialty items in batches. It updates shared materials across professions and keeps unrelated prices. **Scan All** refreshes the whole catalog.

The route shows how many crafted items to keep and any extra component crafts needed in later steps. **Shop this recipe** checks current inventory for that recipe. **Shop skill range** also includes tools and rank preparations scheduled within that interval.

When you make materials such as cloth bolts, the route estimates how far those crafts advance your profession before counting the finished items. The step shows the expected skill after making the materials. Bolts in your bags or bank and bolts bought at auction give no new points. If your actual skill gains differ, enter your current skill in **Start** and calculate again.

Expand a route step to see materials and alternative recipes. In **Shopping List**, compare the Auction House and vendor subtotals, view all materials or purchases by step, and copy the full list. The planner includes a reference price for each trainer recipe in the catalog, including recipes used to make components. It charges once per new lesson. Known recipes cost nothing. If your character recorded a trainer quote, that price takes priority. Expand a step to see each fee and its source.

Open **Trainers** to look up each rank for Horde and Alliance, even before your first scan. The route shows where your faction can raise its skill cap. An on-screen reminder appears when your character qualifies and again if you reach the cap before training. Cooking and First Aid list the Expert books and Artisan quests.

Rank requirements and locations were checked against the Forever trainer guides for [Alchemy](https://www.wow-professions.com/forever/alchemy-trainers), [Blacksmithing](https://www.wow-professions.com/forever/blacksmithing-trainers), [Cooking](https://www.wow-professions.com/forever/cooking-trainers), [Enchanting](https://www.wow-professions.com/forever/enchanting-trainers), [Engineering](https://www.wow-professions.com/forever/engineering-trainers), [First Aid](https://www.wow-professions.com/forever/first-aid-trainers), [Leatherworking](https://www.wow-professions.com/forever/leatherworking-trainers) and [Tailoring](https://www.wow-professions.com/forever/tailoring-trainers).

The Working Overtime toggle uses the character's applied Legacy ranks. The estimate multiplies the base skill-up chance by 1.04 to 1.20, caps it at 100%, and gives grey recipes no skill-up chance. The exact server formula is unconfirmed. The planner consumes the cheapest available price tiers across all steps and shows weighted unit prices and subtotals. It can buy bars, smelt ore, or use both when the character has sufficient Mining. The panel flags minimum-price estimates and quantities with insufficient stock. Saved tier data works away from the Auction House. Verified tiers are reused for up to 10 minutes within the same scan. The planner refreshes the estimates as missing crafted-item values become available. Craft counts are estimates.

The planner subtracts crafting materials already in the character's bags and personal bank, and checks stock again before the purchase assistant searches for listings. The Shopping List shows which materials to retrieve.

Enable **Disenchant return** on a character with Enchanting to compare vendor returns with the estimated material value after a 5% auction fee. The reference outcomes come from the [WoW Forever disenchanting guide](https://www.wow-professions.com/forever/disenchanting-guide). Actual loot and sale prices can vary.

Enable **Sell crafts on AH** to estimate revenue from selling leftover tradable items at Auctionator's unit prices after a 5% fee. This per-character preference works with either source for material costs. A completed Auctionator full scan records which items were listed. Until the first such scan with Compass enabled, the planner uses Auctionator's last known price for each item. A quoted item is valued at auction even if the vendor would pay more. Bound or unquoted items use vendor or enabled disenchant returns. The estimate assumes all surplus units sell and excludes deposits lost on expired auctions. Hover over **Est. AH return** for the revenue breakdown and expand a step for alternatives.

Open **Specializations** to see craft opportunities at skill 250 and above. The estimate uses the materials for the first craft, any known recipe costs, and the prices in the latest auction scan. The Listed column is active supply. Eligible recipes can be applied to part of the route. Use the profession scan or Scan All to refresh specialty item prices.

Enchanting routes compare buying essences directly with splitting one Greater into three Lesser or combining three Lesser into one Greater. The shopping list shows the quantities to buy and convert, using available price tiers and materials in your bags and bank.

## Auctionator prices

With Auctionator enabled, click **Source: Compass** to select **Source: Auctionator**. Run a Full Scan in Auctionator, then click **Refresh Prices** to read its saved prices, including away from the Auction House. The choice is saved per character. Auctionator provides the last known minimum unit price for each item. **Calculate route** can check current quantities and tiers while the Auction House is open. The shopping assistant checks live listings before each purchase.

## Material availability

The route, shopping list, and purchase assistant show special crafting requirements. By default the route waits until the skill needed to place a station. Enable **Use shared stations** for a profession if you can use a station another player placed. Engineering recipes that need a Gyromatic Micro-Adjustor can use one you already own or wait until skill 175 to make it.

Limited-stock vendor offers are excluded from material costs. The route can use owned materials, craft components, or buy from the Auction House. One-time recipe or book purchases can still show a limited-stock vendor with an availability warning.

## Recipe learning options

Expand a step in Route or Shopping List, or a recipe in Specializations, to see its known sources. The planner checks your faction, the skill at that step and any teaching item in your bags or bank. For recipes and profession ranks, the planner recommends the closest eligible capital trainer. When only out-of-town trainers teach the skill, it recommends the nearest one with a known location. Only the selected method is included in the cost.

## Data and credits

- Teaching-item vendor observations (launch builds), quest rewards and NPC drops (build 71139) are adapted from [Efficient Games](https://github.com/JIVESCORP/eg-link-output-wowf/tree/a7aa4e03b3c371c0f7f3f099531f38fe0ce2f417/data/wowf) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)).

- Recipes with both a book and a trainer were cross-checked by spell ID against the [Forever trainer observations](https://github.com/JIVESCORP/eg-link-output-wowf/tree/a7aa4e03b3c371c0f7f3f099531f38fe0ce2f417/data/wowf) (Efficient Games, CC BY 4.0), the [Forever client skill records](https://wago.tools/db2/SkillLineAbility?build=1.60.1.71037), and the [Forever trainer entry for Lucan Cordell](https://www.wowhead.com/forever/npc=1317/lucan-cordell). Some recipes have different skill requirements for the [teaching item](https://www.wowhead.com/forever/item=253886/pattern-novice-arcanists-sash) and the [trainer lesson](https://zephras.com/forever/enUS/npc/3484/).

- The [Silk Bandage trainer records](https://zephras.com/forever/enUS/spell/7928/) provide the reference fee. [Manual: Heavy Silk Bandage](https://www.wowhead.com/forever/item=16112/manual-heavy-silk-bandage) teaches the separate heavy recipe.

- Trainer service lists, locations and faction observations are adapted from [Efficient Games' WoW Forever data](https://github.com/JIVESCORP/eg-link-output-wowf/tree/f68c07871e68811867c38b6ba195b0f87cf7577d/data/wowf) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Each lesson uses its own spell ID. Rank locations are supplemented by the [Forever profession trainer guides](https://timesaver.gg/tools/wow-forever/professions/blacksmithing) and the original rank destinations. The directory filters by faction and compares straight-line positions on the same world map. Where positions cannot be compared, it shows a known location. Opening a trainer can add confirmed lessons for other characters on your realm and faction.

- Training levels for cloth bolts, Woolen Bag and Runecloth Belt were checked against the [WoW Forever Tailoring tables](https://wowforever.wclbox.com/en/zhuanye/tailoring).

- Recipe training fees are keyed by learned spell ID. Reference prices come from the [Timesaver profession tables](https://timesaver.gg/tools/wow-forever/professions/engineering), which credit Wowhead Forever. Where available, we use a trainer quote recorded at Neutral or Friendly standing from [Efficient Games' WoW Forever data](https://github.com/JIVESCORP/eg-link-output-wowf/tree/c1bf99bc2835bbe1b2dad82fb99f994c0cfffe33/data/wowf), adapted under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Your trainer may offer a different price. [Goldthorn Tea](https://www.wowhead.com/forever/spell=13028/goldthorn-tea) and the [three First Aid lessons after Triage](https://www.wowhead.com/forever/guide/professions/first-aid/overview) are free through NPC dialogue.

- Station and tool requirements come from the WoW Forever 1.60.1.71091 client tables [SpellCastingRequirements](https://wago.tools/db2/SpellCastingRequirements?build=1.60.1.71091), [SpellFocusObject](https://wago.tools/db2/SpellFocusObject?build=1.60.1.71091), and [SpellTotems](https://wago.tools/db2/SpellTotems?build=1.60.1.71091).
- Game data © Blizzard Entertainment. Spell names, reagents, produced items and skill color thresholds were validated against the [WoW Forever 1.60.1.71037 client tables](https://wago.tools/db2/SkillLineAbility?build=1.60.1.71037). Green thresholds use the midpoint of yellow and grey. When a recipe's learning threshold lacks a reliable source, the catalog uses its yellow threshold as a conservative planning estimate. The release omits five entries that lacked a matching client spell ID in this build. Recipe sourcing and specialization rules also include curated overrides.
- Supplementary teaching-item and training data from [LibProfessionDB 1.10.1](https://www.curseforge.com/wow/addons/libprofessiondb/files/9653856), copyright Pimptasty, MIT. Its license is included in `LICENSE-ProfessionDB.txt`.
- Faction labels use recipe-vendor facts from the [WCLBox Forever profession catalog](https://wowforever.wclbox.com/en/zhuanye). The locations for [Kor'geld and Soolie Berryfizz](https://wow-forever.gg/db/items/13478-recipe-elixir-of-superior-defense/) are included with the recipe.
- Supplementary vendor offers adapted from [Efficient Games](https://github.com/JIVESCORP/eg-link-output-wowf/tree/45f58b070b84501f8001bdcad43864aa929a6a4b/data/wowf) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Values are converted to copper per unit, filtered to gold-priced offers, and grouped by faction. The addon also learns prices from vendors you visit.

Third-party materials retain their respective notices and terms. TradeSkill Compass is an independent addon for WoW Forever.
