# TradeSkill Compass

TradeSkill Compass plans profession leveling in World of Warcraft: Forever 1.60.1. It covers Alchemy, Blacksmithing, Cooking, Enchanting, Engineering, First Aid, Leatherworking and Tailoring.

Open the addon from the minimap, next to the Auction House, or with `/tscompass`. Pick a profession, start skill and target. Visit an auctioneer and press **Scan AH** to find listed items. With the Auction House open, press **Calculate route** to check quantities at each price for the selected range. **Stop price check** uses the tiers received so far. Completed scans are shared by characters on the same realm and faction. Use **Net cost** to account for vendor resale or **Upfront** to plan your initial spend.

Expand a route step to see materials and alternative recipes. In **Shopping List**, compare the Auction House and vendor subtotals, view all materials or purchases by step, and copy the full list. The planner includes a reference price for each trainer recipe in the catalog, including recipes used to make components. It charges once per new lesson. Known recipes cost nothing. If your character recorded a trainer quote, that price takes priority. Expand a step to see each fee and its source.

Open **Trainers** to look up each rank for Horde and Alliance, even before your first scan. The route shows where your faction can raise its skill cap. An on-screen reminder appears when your character qualifies and again if you reach the cap before training. Cooking and First Aid list the Expert books and Artisan quests.

Rank requirements and locations were checked against the Forever trainer guides for [Alchemy](https://www.wow-professions.com/forever/alchemy-trainers), [Blacksmithing](https://www.wow-professions.com/forever/blacksmithing-trainers), [Cooking](https://www.wow-professions.com/forever/cooking-trainers), [Enchanting](https://www.wow-professions.com/forever/enchanting-trainers), [Engineering](https://www.wow-professions.com/forever/engineering-trainers), [First Aid](https://www.wow-professions.com/forever/first-aid-trainers), [Leatherworking](https://www.wow-professions.com/forever/leatherworking-trainers) and [Tailoring](https://www.wow-professions.com/forever/tailoring-trainers).

The Working Overtime toggle uses the character's applied Legacy ranks. The estimate multiplies the base skill-up chance by 1.04 to 1.20, caps it at 100%, and gives grey recipes no skill-up chance. The exact server formula is unconfirmed. The planner consumes the cheapest available price tiers across all steps and shows weighted unit prices and subtotals. It can buy bars, smelt ore, or use both when the character has sufficient Mining. The panel flags minimum-price estimates and quantities with insufficient stock. Saved tier data works away from the Auction House. Verified tiers are reused for up to 10 minutes within the same scan. The planner refreshes the estimates as missing crafted-item values become available. Craft counts are estimates.

The planner subtracts crafting materials already in the character's bags and personal bank, and checks stock again before the purchase assistant searches for listings. The Shopping List shows which materials to retrieve.

Enable **Disenchant return** on a character with Enchanting to compare vendor returns with the estimated material value after a 5% auction fee. The reference outcomes come from the [WoW Forever disenchanting guide](https://www.wow-professions.com/forever/disenchanting-guide). Actual loot and sale prices can vary.

Open **Specializations** to see craft opportunities at skill 250 and above. The estimate uses the materials for the first craft, any known recipe costs, and the prices in the latest auction scan. The Listed column is active supply. Eligible recipes can be applied to part of the route. Run a fresh Scan AH to populate crafted-product prices after upgrading.

Enchanting routes compare buying essences directly with splitting one Greater into three Lesser or combining three Lesser into one Greater. The shopping list shows the quantities to buy and convert, using available price tiers and materials in your bags and bank.

## Auctionator prices

With Auctionator enabled, click **Source: Compass** to select **Source: Auctionator**. Run a Full Scan in Auctionator, then click **Refresh Prices** to read its saved prices, including away from the Auction House. The choice is saved per character. Auctionator provides the last known minimum unit price for each item. **Calculate route** can check current quantities and tiers while the Auction House is open. The shopping assistant checks live listings before each purchase.

## TradeSkillMaster prices

TradeSkillMaster (TSM) is optional. Enable the TSM addon for your WoW client and use the TSM Desktop App to sync AuctionDB data for your market. Click the **Source** button until it shows **TradeSkillMaster**, then click **Refresh Prices**. This reads the data available to the TSM addon and recalculates the route with the Auction House closed. [TSM Desktop App setup](https://support.tradeskillmaster.com/tsm-desktop-application/how-do-i-set-up-the-tsm-desktop-application)

The **TSM price string** field accepts custom TSM expressions. The default, `first(dbminbuyout, dbmarket)`, uses the latest minimum buyout when available and falls back to market value. Click **Save price string** or press Enter to apply the expression and refresh. The source and expression are saved per character. Items without a usable quote from TSM have no TSM price.

TSM supplies per-unit estimates. Current stock and price tiers come from live Auction House queries. Use **Calculate route** with the Auction House open to check tiers, and the shopping assistant will verify live listings before each purchase.

## Material availability

The route, shopping list, and purchase assistant show special crafting requirements. By default the route waits until the skill needed to place a station. Enable **Use shared stations** for a profession if you can use a station another player placed. Engineering recipes that need a Gyromatic Micro-Adjustor can use one you already own or wait until skill 175 to make it.

Limited-stock vendor offers are excluded from material costs. The route can use owned materials, craft components, or buy from the Auction House. One-time recipe or book purchases can still show a limited-stock vendor with an availability warning.

## Data and credits

- Recipe training fees are keyed by learned spell ID. Reference prices come from the [Timesaver profession tables](https://timesaver.gg/tools/wow-forever/professions/engineering), which credit Wowhead Forever. Where available, we use a trainer quote recorded at Neutral or Friendly standing from [Efficient Games' WoW Forever data](https://github.com/JIVESCORP/eg-link-output-wowf/tree/c1bf99bc2835bbe1b2dad82fb99f994c0cfffe33/data/wowf), adapted under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Your trainer may offer a different price. [Goldthorn Tea](https://www.wowhead.com/forever/spell=13028/goldthorn-tea) and the [three First Aid lessons after Triage](https://www.wowhead.com/forever/guide/professions/first-aid/overview) are free through NPC dialogue.

- Station and tool requirements come from the WoW Forever 1.60.1.71091 client tables [SpellCastingRequirements](https://wago.tools/db2/SpellCastingRequirements?build=1.60.1.71091), [SpellFocusObject](https://wago.tools/db2/SpellFocusObject?build=1.60.1.71091), and [SpellTotems](https://wago.tools/db2/SpellTotems?build=1.60.1.71091).
- Game data © Blizzard Entertainment. Spell names, reagents, produced items and skill color thresholds were validated against the [WoW Forever 1.60.1.71037 client tables](https://wago.tools/db2/SkillLineAbility?build=1.60.1.71037). Green thresholds use the midpoint of yellow and grey. When a recipe's learning threshold lacks a reliable source, the catalog uses its yellow threshold as a conservative planning estimate. The release omits five entries that lacked a matching client spell ID in this build. Recipe sourcing and specialization rules also include curated overrides.
- Supplementary teaching-item and training data from [LibProfessionDB 1.10.1](https://www.curseforge.com/wow/addons/libprofessiondb/files/9653856), copyright Pimptasty, MIT. Its license is included in `LICENSE-ProfessionDB.txt`.
- Supplementary vendor offers adapted from [Efficient Games](https://github.com/JIVESCORP/eg-link-output-wowf/tree/45f58b070b84501f8001bdcad43864aa929a6a4b/data/wowf) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Values are converted to copper per unit, filtered to gold-priced offers, and grouped by faction. The addon also learns prices from vendors you visit.

Third-party materials retain their respective notices and terms. TradeSkill Compass is an independent addon for WoW Forever.
