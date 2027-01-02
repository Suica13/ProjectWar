// node tools/import-0079-t1.mjs <GW_BattleUniverse_DLC_0079> <ProjectGreed>
import { readFileSync, writeFileSync, existsSync, mkdirSync, copyFileSync } from "node:fs";
import { resolve } from "node:path";
import { createRequire } from "node:module";
import assert from "node:assert/strict";

const [, , mod, greed] = process.argv;
assert(mod && greed, "Expected paths to the 0079 MOD and ProjectGreed");
const require = createRequire(import.meta.url);
const economy = require(resolve(greed, "shared/economy.js"));
const production = require(resolve(greed, "shared/production-data.cjs"));
const read = file => readFileSync(file, "utf8").replace(/\r/g, "");
const catalog = new Map(JSON.parse(read("data/catalog.json")).units.map(u => [u.id, u]));
const prices = {};
// Missing factory entries use Greed's own chassis references first.
const equivalents = { MS_06T: "MS_06F", RGM_79T: "RGM_79_E", WhiteBase: "PegasusClass",
  FF_X7Bst_II: "FF_X7Bst", G_Bull_Easy: "G_Fighter" };
for (const id of catalog.keys()) {
  const source = economy.unitOffer(id) ? id : production.repairPriceReferences[id] || equivalents[id];
  assert(source, "Missing production price for " + id);
  // Use the real single-chassis quote even when the Greed kit is WIP.
  const kit = production.defaultKits[source];
  const offer = economy.productionOffer(source, kit, production, { [source + "__" + kit]: {} });
  assert(offer && offer.money + offer.supplies > 0, "Invalid price for " + id);
  prices[id] = { purchasePrice: offer.money, purchaseMaterials: offer.supplies };
  if (source !== id) prices[id].reference = source;
}

const tree = resolve(mod, "Units/TechTree");
const factions = { EFSF: "地球联邦军", ZEON: "吉翁公国军" };
const projects = [];
// Match extra playable variants to their chassis or development line.
const extras = {
  EFSF_BaseTech: ["RGM_79T"], EFSF_AntiMSPlan: ["MS_06F_EFSF"], EFSF_GMDevelopmentPlan: ["RGM_79L"],
  ZEON_BaseTech: ["MS_05S", "MS_06T"], ZEON_ZakuIILateTypeDevelopmentPlan: ["MS_06R_3S"]
};
const layout = {
  BaseTech: [0,1], AntiMSPlan: [1,1], EarlyTypeMSDevelopmentPlan: [2,1],
  OperationVDataRecoveryProject: [3,1], GMDevelopmentPlan: [4,1],
  BlueDestinyProject: [3,0], PaleRiderProject: [4,0], HeavyGuncannonPlan: [4,2],
  GroundTypeZakuDevelopmentPlan: [1,1], GroundTypeMSDevelopmentPlan: [2,1],
  NewGroundTypeMSDevelopmentPlan: [3,1], ZakuIILateTypeDevelopmentPlan: [4,1],
  "603TestTeam": [3,0], PezunProject: [4,0],
  GoufFlightTypeDevelopmentPlan: [3,2], ApsarasDevelopmentPlan: [4,2]
};
for (const faction in factions) {
  const side = faction + "_0079";
  const dir = resolve(tree, "Tech/Faction", side);
  const page = read(resolve(tree, "Core/Faction", side, "TechTree_UI_Page_" + side + "_00.ini"));
  const actions = read(resolve(dir, "TechList_" + side + ".ini"));
  const idOf = key => key.endsWith("_BaseTech") ? faction.toLowerCase() + "_early" : key;
  for (const [, key] of page.matchAll(/^onCreateSpawnUnitOf:(Tech_\w+)/gm)) {
    const suffix = key.split("_0079_")[1];
    const path = resolve(dir, "Common", key + ".ini");
    const spec = read(existsSync(path) ? path : path + ".ini");
    const field = name => spec.match(new RegExp("^" + name + ":(.+)$", "m"))[1].trim();
    const section = actions.split("[hiddenAction_" + key + "_Awake]")[1].split("[hiddenAction_" + key + "_NotByOther]")[0];
    const cost = name => Number(section.match(new RegExp("_" + name + "=(\\d+)"))[1]);
    const initial = suffix === "BaseTech";
    const requires = initial ? [] : [...spec.match(/^@global Unlocked=(.*)/m)[1].matchAll(/includes='(Tech_\w+)'/g)].map(m => idOf(m[1]));
    assert(initial || requires.length, "Missing prerequisites for " + key);
    const units = [...section.matchAll(/^Unlock_(\w+)/gm)].map(m => m[1])
      .filter(id => !/^(Factory_|Turret_|Wall_|Refinery_|Institute_|SupplyDepot_|Academy_|Beacon_|HLV_|Pilot_)/.test(id));
    units.push(...(extras[faction + "_" + suffix] || []));
    const [col,row] = layout[suffix];
    const icon = catalog.get(spec.match(/IconImage=.*\/(\w+)\.png/)?.[1])?.icon;
    projects.push({ id: idOf(key), faction, era: "UC0079", name: field("displayText_zh"),
      description: field("displayDescription_zh"), initial, requires, conditions: [],
      cost: cost("TechPoint"), costs: { credits: cost("Money"), materials: cost("Resource") },
      position: [15 + col * 265, 12 + row * 148], emblem: ["research","production","special"][row],
      ...(icon ? { icon } : {}), units });
  }
}
assert.equal(projects.length, 17);
for (const item of projects) {
  for (const parent of item.requires) assert(projects.some(p => p.id === parent && p.faction === item.faction));
  for (const id of item.units) if (catalog.has(id)) assert(catalog.get(id).tags.includes(item.faction), id);
}
const reserved_units = {};
for (const id of new Set(projects.flatMap(p => p.units))) {
  if (catalog.has(id)) continue;
  const spec = read(resolve(mod, "Units/BattleUnits", id, id + ".ini"));
  const name = spec.match(/^displayText_zh:(.+)$/m)[1].trim();
  const icon = "assets/ui/technology/" + id + ".png";
  mkdirSync("assets/ui/technology", { recursive: true });
  copyFileSync(resolve(mod, "Resource/Image/Units/Icon", id + ".png"), icon);
  reserved_units[id] = { name, icon: "res://" + icon, wip: true };
}
writeFileSync("data/technology.json", JSON.stringify({ factions, reserved_units, projects }, null, 2) + "\n");
writeFileSync("data/production_prices.json", JSON.stringify(prices, null, 2) + "\n");
console.log(projects.length, "projects,", Object.keys(prices).length, "prices,", projects.flatMap(p => p.units).length, "unit unlocks");
