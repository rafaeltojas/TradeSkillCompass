# TradeSkill Compass

Plan profession leveling from 1 to 300 in World of Warcraft: Forever. Use Auction House prices, vendor prices and the materials in your bags and bank to choose recipes and build a shopping list.

## Download and install

1. Open the [latest release](https://github.com/rafaeltojas/TradeSkillCompass/releases/latest) and download the **TradeSkillCompass-x.y.z.zip** file under **Assets**.
2. Extract the **TradeSkillCompass** folder into `World of Warcraft\_forever_\Interface\AddOns\`. The file `TradeSkillCompass.toc` belongs directly inside that folder.
3. Launch the game or reload the interface. Type `/tscompass` or click the minimap button to open the planner.

See the [addon guide and data credits](TradeSkillCompass/README.md) for supported professions and how to estimate costs with a Compass scan, Auctionator, or optional TradeSkillMaster AuctionDB prices.

## Publishing a version

Update the version in `TradeSkillCompass/TradeSkillCompass.toc` and push the changes to `main`. GitHub Actions tests the planner, builds the installable ZIP and attaches it to the release tagged with that version. Published versions keep their original ZIP.

For a local build, run `python tools/package.py` from the repository root. The ZIP is written to `dist/`.
