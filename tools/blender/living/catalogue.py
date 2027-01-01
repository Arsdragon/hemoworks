"""Shared shelf order for the Blender library, website and game asset checks."""
ORDER = """heart lung gut liver membrane mast_cell antibody_gland
lymph_node nerve_node stem_cell pump macrophage complement spleen
nk_cell vessel artery valve spore_mite driller phage
spore_mother spore_sac tumor mite_armor mite_fast mite_split mite_regen""".split()
LABELS = ["Heart", "Lung", "Gut", "Liver", "Membrane", "Mast cell", "Antibody gland",
          "Lymph node", "Nerve node", "Stem cell", "Pump", "Macrophage", "Complement", "Spleen",
          "NK cell", "Vessel", "Artery", "Valve", "Spore mite", "Driller", "Phage",
          "Spore mother", "Spore sac", "Tumor", "Armored", "Swift", "Splitter", "Regenerator"]
FAMILIES = ["Tissue", "Circulation", "Infection", "Elite"]

# Prefixes of labelled objects in the native scene. The GLB exporter splits
# only shared materials at the boundary, keeping one animation per model.
FOCUS = {
    "heart": ("AV filament", "Atrial tributary", "Circumflex", "Coronary branch", "Descending artery", "Dorsal aorta", "Elastic lamella", "Nodal sinus", "Pacemaker", "Sinoatrial rosette",),
    "lung": ("Cartilage rib", "Lower lobe", "Main bronchus", "Terminal bronchiole", "Trachea", "Upper lobe", "Air sac", "Alveolar cup", "Gas exchange",),
    "gut": ("Ileum", "Cecal valve", "Glucose", "Mesenteric arch",),
    "liver": ("Gall", "Biliary duct", "Bile canaliculus",),
    "membrane": ("Channel", "Memnuc", "Mempore", "Cytoskeleton", "Nuclear envelope",),
    "mast_cell": ("Histamine", "Secretory granule", "Released histamine", "Signal",),
    "antibody_gland": ("Ab", "Receptor collar", "Variable region",),
    "lymph_node": ("Collecting vessel", "Efferent trunk", "Follicle", "Lymphocyte", "Medullary follicle",),
    "nerve_node": ("Dend", "Knob", "Action potential", "Axonal bridge", "Myelin sheath",),
    "stem_cell": ("Snuc", "Chromatin", "Daughter nucleus", "Nucleolus", "Furrow", "Seam",),
    "pump": ("Mobile leaflet", "Valve", "Core", "Inflow", "Spiral fibre",),
    "macrophage": ("Captured pathogen", "Phagosome", "Lysosome",),
    "complement": ("C6 bridge", "C9 protein", "Lytic pore", "Stave",),
    "spleen": ("Germinal centre", "Pulp satellite", "Return tract", "Splenic branch", "Splenic hilum", "White pulp",),
    "nk_cell": ("Nktip", "Spike", "Cytolytic fibre", "Lytic granule",),
    "vessel": ("Erythrocyte",),
    "artery": ("Erythrocyte", "Helical fibre",),
    "valve": ("Semilunar valve", "Valve lip", "Valvular chord", "Commissure", "Flexible seal",),
    "spore_mite": ("Femur", "Hinge", "Knee guard", "Tarsus", "Tibial cuff",),
    "driller": ("Cutting edge", "Spiral drill", "Drill collar",),
    "phage": ("Viral genome", "Contractile sheath", "Baseplate", "Fibre joint", "Filament", "Hinge light", "Tarsus",),
    "spore_mother": ("Brood sac", "Embryo", "Hatch lip",),
    "spore_sac": ("Rhizoid", "Root tip", "Conidium", "Sporangium", "Spore pore", "Pore",),
    "tumor": ("Troot", "Root ganglion", "Tendril spot", "Aberrant growth",),
    "mite_armor": ("Keel", "Nacre", "Pectoral plate",),
    "mite_fast": ("Propulsor", "Race stripe", "Stream fin", "Vent", "Wake filament",),
    "mite_split": ("Brood pedicle", "Fission sac", "Pericarp", "Twin",),
    "mite_regen": ("Regeneration ring", "Restoration marker", "Shield bead",),
}

# A single 4 x 4 sheet per independently drawn battlefield species. The
# connected walls and flowing network use procedural geometry.
FIELD_PIXELS = {key: 128 for key in ORDER if key not in {"membrane", "vessel", "artery", "valve"}}
FIELD_PIXELS.update(heart=256, lung=192, gut=160, liver=160, spore_mother=256, tumor=192, spore_sac=160, driller=144)
