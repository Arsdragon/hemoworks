extends RefCounted
## Shared by the world and both tactical charts. Only the active painting
## is loaded. Ward rehearsals use the campaign level id and the same colors.
# Low tissue, high tissue, reflected light, outer lip and plankton.
const REGIONS := {
	"reef": ["#995778", "#f7b19c", "#ffe4c5", "#ff7890", "#ffb9cf"],
	"lagoon": ["#46649b", "#6ed4c2", "#dbfff5", "#60f9dc", "#9dfff3"],
	"dunes": ["#9a536e", "#f8b58c", "#ffebba", "#ffa356", "#ffda8b"],
	"ash": ["#534967", "#a195a0", "#e9c2a8", "#f49a73", "#ffb271"],
	"candy": ["#795695", "#ec9ccc", "#ffe4f2", "#ff92d2", "#ffb5ec"],
	"artery": ["#895078", "#f0b593", "#fff4d1", "#ffcb83", "#ffe29a"],
	"rhythm": ["#933365", "#fa99b7", "#fff7c0", "#ff997b", "#ffafa6"],
	"pollen": ["#607271", "#edbc87", "#fff5b3", "#faba4b", "#ffe469"],
	"clot": ["#673667", "#f7a296", "#ffded4", "#fc6180", "#ff928d"],
	"bloom": ["#456680", "#8fd5b6", "#faffcb", "#91ff98", "#e7ff89"],
	"mirror": ["#554179", "#b3a5ed", "#fff0f8", "#efa4ff", "#9ee9ff"]
}
const ENVIRONMENTS := {
	"drill_core": "artery", "ark_heart": "rhythm", "allergy": "pollen",
	"thrombosis": "clot", "tumor": "bloom", "autoimmune": "mirror"
}


static func scene(model: Sim) -> String:
	return ENVIRONMENTS.get(model.level_id, MapView.biome_for(model))


static func swatches(model: Sim) -> Array:
	return REGIONS[scene(model)]
