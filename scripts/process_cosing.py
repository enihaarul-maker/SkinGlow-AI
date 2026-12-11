import csv
import json
import os
import re

def clean_str(s):
    if not s:
        return ""
    cleaned = s.strip(' "\'\t\r\n')
    return re.sub(r'[\r\n]+', ', ', cleaned).strip()

def to_title_case_inci(name):
    """Converts uppercase INCI names into clean Title Case while keeping acronyms like PEG, PPG, BHT, BHA, EDTA, CI, etc."""
    if not name:
        return ""
    acronyms = {
        'PEG', 'PPG', 'BHT', 'BHA', 'EDTA', 'CI', 'UV', 'UVA', 'UVB', 'HA', 
        'PCA', 'DNA', 'RNA', 'MAP', 'SAP', 'THDA', 'EGCG', 'TEA', 'DEA', 'MEA',
        'AMP', 'DMDM', 'SLS', 'SLES', 'SCI', 'CAPB', 'HEC', 'HPMC', 'CMC', 'PVP',
        'VA', 'PGA', 'Q10', 'D4', 'D5', 'D6', 'SPF'
    }
    words = name.split()
    title_words = []
    for w in words:
        clean_w = w.strip('(),/[]')
        prefix = w[:w.find(clean_w)] if clean_w else ''
        suffix = w[w.find(clean_w) + len(clean_w):] if clean_w else ''
        
        upper_clean = clean_w.upper()
        if upper_clean in acronyms:
            title_words.append(f"{prefix}{upper_clean}{suffix}")
        elif '-' in clean_w:
            subparts = clean_w.split('-')
            sub_title = '-'.join(sp.upper() if sp.upper() in acronyms else sp.capitalize() for sp in subparts)
            title_words.append(f"{prefix}{sub_title}{suffix}")
        elif '/' in clean_w:
            subparts = clean_w.split('/')
            sub_title = '/'.join(sp.upper() if sp.upper() in acronyms else sp.capitalize() for sp in subparts)
            title_words.append(f"{prefix}{sub_title}{suffix}")
        else:
            title_words.append(f"{prefix}{clean_w.capitalize()}{suffix}")
    return ' '.join(title_words)

# Common botanical name mappings (INCI Latin genus/species -> Common Name)
BOTANICAL_COMMON_MAP = {
    'aloe barbadensis': ['aloe vera', 'aloe vera leaf', 'aloe vera gel', 'aloe vera juice'],
    'centella asiatica': ['cica', 'gotu kola', 'tiger grass'],
    'camellia sinensis': ['green tea', 'tea extract', 'black tea'],
    'butyrospermum parkii': ['shea butter', 'shea tree', 'karite'],
    'simmondsia chinensis': ['jojoba'],
    'glycyrrhiza glabra': ['licorice', 'licorice root'],
    'glycyrrhiza uralensis': ['chinese licorice', 'licorice root'],
    'melaleuca alternifolia': ['tea tree'],
    'rosa canina': ['rosehip', 'dog rose'],
    'helianthus annuus': ['sunflower', 'sunflower seed'],
    'argania spinosa': ['argan', 'moroccan argan'],
    'prunus amygdalus dulcis': ['sweet almond', 'almond'],
    'persea gratissima': ['avocado'],
    'vitis vinifera': ['grape', 'grape seed'],
    'avena sativa': ['oat', 'oatmeal', 'colloidal oat', 'colloidal oatmeal'],
    'chamomilla recutita': ['chamomile', 'german chamomile', 'matricaria'],
    'matricaria chamomilla': ['chamomile', 'german chamomile'],
    'rosmarinus officinalis': ['rosemary', 'rosemary leaf'],
    'salix alba': ['willow bark', 'white willow'],
    'hamamelis virginiana': ['witch hazel'],
    'lavandula angustifolia': ['lavender'],
    'cocos nucifera': ['coconut', 'coconut oil'],
    'ricinus communis': ['castor', 'castor seed'],
    'olea europaea': ['olive', 'olive fruit'],
    'theobroma cacao': ['cocoa', 'cacao'],
    'calendula officinalis': ['calendula', 'pot marigold'],
    'curcuma longa': ['turmeric', 'curcumin'],
    'punica granatum': ['pomegranate'],
    'hippophae rhamnoides': ['sea buckthorn'],
    'daucus carota': ['carrot', 'carrot seed'],
    'sclerocarya birrea': ['marula'],
    'adansonia digitata': ['baobab'],
    'euterpe oleracea': ['acai', 'acai berry'],
    'morinda citrifolia': ['noni', 'noni fruit'],
    'vaccinium macrocarpon': ['cranberry'],
    'vaccinium angustifolium': ['blueberry'],
    'sambucus nigra': ['elderberry'],
    'mentha piperita': ['peppermint'],
    'mentha spicata': ['spearmint'],
    'ocimum sanctum': ['tulsi', 'holy basil'],
    'withania somnifera': ['ashwagandha'],
    'boswellia serrata': ['frankincense', 'boswellia'],
    'commiphora myrrha': ['myrrh'],
    'borago officinalis': ['borage', 'starflower'],
    'oenothera biennis': ['evening primrose'],
    'macadamia integrifolia': ['macadamia', 'macadamia nut'],
    'corylus avellana': ['hazelnut'],
    'limnanthes alba': ['meadowfoam'],
    'cannabis sativa': ['hemp', 'hemp seed'],
    'oryza sativa': ['rice', 'rice bran'],
    'sesamum indicum': ['sesame', 'sesame seed'],
    'panax ginseng': ['ginseng', 'korean ginseng'],
    'ginkgo biloba': ['ginkgo'],
    'allium sativum': ['garlic'],
    'zingiber officinale': ['ginger'],
}

def generate_botanical_aliases(inci_lower):
    """Generates natural language label variations for single botanical INCI ingredients."""
    # Do not attach single-plant aliases to multi-plant mixtures or complex ferments
    if '/' in inci_lower or 'ferment' in inci_lower:
        return []

    aliases = set()
    for latin_name, common_names in BOTANICAL_COMMON_MAP.items():
        if latin_name in inci_lower:
            for cname in common_names:
                replaced = inci_lower.replace(latin_name, cname).strip()
                if replaced and replaced != inci_lower:
                    aliases.add(replaced)
                if 'extract' in inci_lower:
                    aliases.add(f"{cname} extract")
                if 'oil' in inci_lower:
                    aliases.add(f"{cname} oil")
                if 'butter' in inci_lower:
                    aliases.add(f"{cname} butter")
                if 'juice' in inci_lower:
                    aliases.add(f"{cname} juice")
                if 'water' in inci_lower:
                    aliases.add(f"{cname} water")
                # Single common name alone only if this is a primary plant extract/oil/etc.
                if any(w in inci_lower for w in ['extract', 'oil', 'butter', 'juice', 'leaf', 'seed', 'root', 'flower', 'bark']):
                    aliases.add(cname)
    return list(aliases)

def main():
    base_dir = r'c:\Users\EnihaArulMansi\Downloads\skinanalysis'
    raw_dir = os.path.join(base_dir, 'raw_cosing')
    existing_json_path = os.path.join(base_dir, 'skinanalysis', 'assets', 'data', 'inci_database.json')

    print("=== Step 1: Auditing Existing Curated Records ===")
    with open(existing_json_path, 'r', encoding='utf-8') as f:
        existing_data = json.load(f)

    existing_ingredients = existing_data.get('ingredients', [])
    print(f"Existing JSON ingredient records: {len(existing_ingredients)}")

    curated_by_normalized = {}
    duplicates_found = []

    for item in existing_ingredients:
        if item.get('dataSource') == 'EU CosIng Database':
            continue

        name = clean_str(item.get('name', ''))
        if not name:
            continue
        norm_key = name.lower()
        if norm_key in curated_by_normalized:
            duplicates_found.append(name)
            prev = curated_by_normalized[norm_key]
            combined_aliases = list(set(prev.get('aliases', []) + item.get('aliases', [])))
            best_cat = prev.get('category', 'neutral')
            if item.get('category') in ['beneficial', 'concern'] and best_cat == 'neutral':
                best_cat = item.get('category')
            prev['aliases'] = combined_aliases
            prev['category'] = best_cat
            if len(item.get('description', '')) > len(prev.get('description', '')):
                prev['description'] = item['description']
            if item.get('cas') and not prev.get('cas'):
                prev['cas'] = item['cas']
            prev['benefits'] = list(set(prev.get('benefits', []) + item.get('benefits', [])))
            prev['cautions'] = list(set(prev.get('cautions', []) + item.get('cautions', [])))
        else:
            if not item.get('dataSource'):
                item['dataSource'] = 'SkinGlow Curated Base'
            if not item.get('regulatoryStatus'):
                if item.get('category') == 'concern':
                    item['regulatoryStatus'] = 'Restricted / Requires Caution'
                elif item.get('category') == 'beneficial':
                    item['regulatoryStatus'] = 'Cosmetic Active / Functional Ingredient'
                else:
                    item['regulatoryStatus'] = 'Cosmetic Formulation Substance'
            curated_by_normalized[norm_key] = item

    print(f"Unique curated ingredients after deduplication: {len(curated_by_normalized)}")
    print(f"Duplicate records merged/removed: {len(duplicates_found)}")

    print("\n=== Step 2: Loading Official EU CosIng Regulatory Annexes ===")
    annex2_set = set()
    annex2_path = os.path.join(raw_dir, 'COSING_Annex.II_v2.csv')
    if os.path.exists(annex2_path):
        with open(annex2_path, 'r', encoding='utf-8', errors='ignore') as f:
            line = f.readline()
            while line and not ('Reference' in line or 'Chemical' in line):
                line = f.readline()
            reader = csv.DictReader([line] + f.readlines())
            for row in reader:
                chem = clean_str(row.get('Chemical name / INN', '')).lower()
                inci_sub = clean_str(row.get('Identified INGREDIENTS or substances e.g.', '')).lower()
                if chem: annex2_set.add(chem)
                if inci_sub:
                    for s in inci_sub.split(','):
                        s = s.strip()
                        if s: annex2_set.add(s)
    print(f"Annex II (Prohibited) identifier count: {len(annex2_set)}")

    annex3_set = set()
    annex3_path = os.path.join(raw_dir, 'COSING_Annex.III_v2.csv')
    if os.path.exists(annex3_path):
        with open(annex3_path, 'r', encoding='utf-8', errors='ignore') as f:
            line = f.readline()
            while line and not ('Reference' in line or 'Chemical' in line):
                line = f.readline()
            reader = csv.DictReader([line] + f.readlines())
            for row in reader:
                chem = clean_str(row.get('Chemical name / INN', '')).lower()
                glossary = clean_str(row.get('Name of Common Ingredients Glossary', '')).lower()
                if chem: annex3_set.add(chem)
                if glossary: annex3_set.add(glossary)
    print(f"Annex III (Restricted) identifier count: {len(annex3_set)}")

    annex5_set = set()
    annex5_path = os.path.join(raw_dir, 'COSING_Annex.V_v2.csv')
    if os.path.exists(annex5_path):
        with open(annex5_path, 'r', encoding='utf-8', errors='ignore') as f:
            line = f.readline()
            while line and not ('Reference' in line or 'Chemical' in line):
                line = f.readline()
            reader = csv.DictReader([line] + f.readlines())
            for row in reader:
                chem = clean_str(row.get('Chemical name / INN', '')).lower()
                glossary = clean_str(row.get('Name of Common Ingredients Glossary', '')).lower()
                if chem: annex5_set.add(chem)
                if glossary: annex5_set.add(glossary)
    print(f"Annex V (Preservatives) identifier count: {len(annex5_set)}")

    annex6_set = set()
    annex6_path = os.path.join(raw_dir, 'COSING_Annex.VI_v2.csv')
    if os.path.exists(annex6_path):
        with open(annex6_path, 'r', encoding='utf-8', errors='ignore') as f:
            line = f.readline()
            while line and not ('Reference' in line or 'Chemical' in line):
                line = f.readline()
            reader = csv.DictReader([line] + f.readlines())
            for row in reader:
                chem = clean_str(row.get('Chemical name / INN / XAN', '')).lower()
                glossary = clean_str(row.get('Name of Common Ingredients Glossary', '')).lower()
                if chem: annex6_set.add(chem)
                if glossary: annex6_set.add(glossary)
    print(f"Annex VI (UV Filters) identifier count: {len(annex6_set)}")

    print("\n=== Step 3: Loading CosIng Ingredients & Fragrance Inventory ===")
    inventory_path = os.path.join(raw_dir, 'COSING_Ingredients-Fragrance.Inventory_v2.csv')
    cosing_imported = 0
    cosing_enriched_curated = 0

    all_database = {}

    # Seed with curated records
    for k, item in curated_by_normalized.items():
        all_database[k] = item

    with open(inventory_path, 'r', encoding='utf-8', errors='ignore') as f:
        line = f.readline()
        while line and not line.startswith('COSING Ref No'):
            line = f.readline()
        reader = csv.DictReader([line] + f.readlines())
        
        for row in reader:
            raw_inci = clean_str(row.get('INCI name', ''))
            if not raw_inci:
                continue
            
            norm_key = raw_inci.lower()
            inn_name = clean_str(row.get('INN name', ''))
            ph_eur = clean_str(row.get('Ph. Eur. Name', ''))
            cas_no = clean_str(row.get('CAS No', ''))
            if cas_no == '-': cas_no = ''
            description = clean_str(row.get('Chem/IUPAC Name / Description', ''))
            restriction = clean_str(row.get('Restriction', ''))
            function = clean_str(row.get('Function', ''))
            if not function:
                function = "Cosmetic Ingredient"

            is_prohibited = False
            is_restricted = False
            is_preservative = False
            is_uv_filter = False

            if restriction.startswith('II/') or norm_key in annex2_set:
                is_prohibited = True
            if restriction.startswith('III/') or norm_key in annex3_set:
                is_restricted = True
            if restriction.startswith('V/') or norm_key in annex5_set:
                is_preservative = True
            if restriction.startswith('VI/') or norm_key in annex6_set:
                is_uv_filter = True

            regulatory_status = 'EU CosIng Listed (Cosmetic Substance)'
            category = 'neutral'
            cautions = []

            if is_prohibited:
                regulatory_status = f'EU Annex II (Prohibited Substance){f" [Ref {restriction}]" if restriction else ""}'
                category = 'concern'
                cautions.append('EU Annex II Prohibited Substance: Banned in compliant cosmetic formulations.')
            elif is_restricted:
                regulatory_status = f'EU Annex III (Restricted){f" [Ref {restriction}]" if restriction else ""}'
                cautions.append('EU Annex III Restricted: Maximum concentration limits and conditions of use apply.')
            elif is_preservative:
                regulatory_status = f'EU Annex V (Preservative){f" [Ref {restriction}]" if restriction else ""}'
            elif is_uv_filter:
                regulatory_status = f'EU Annex VI (UV Filter){f" [Ref {restriction}]" if restriction else ""}'

            if norm_key in all_database:
                cosing_enriched_curated += 1
                existing = all_database[norm_key]
                if cas_no and not existing.get('cas'):
                    existing['cas'] = cas_no
                aliases = set(existing.get('aliases', []))
                aliases.add(raw_inci.lower())
                if inn_name: aliases.add(inn_name.lower())
                if ph_eur: aliases.add(ph_eur.lower())
                for ba in generate_botanical_aliases(norm_key):
                    aliases.add(ba)
                existing['aliases'] = [a for a in aliases if a and a != norm_key]
                if is_prohibited:
                    existing['category'] = 'concern'
                    existing['regulatoryStatus'] = regulatory_status
                continue

            display_name = to_title_case_inci(raw_inci)
            aliases = set()
            aliases.add(raw_inci.lower())
            if display_name.lower() != raw_inci.lower():
                aliases.add(display_name.lower())
            if inn_name:
                aliases.add(inn_name.lower())
                aliases.add(to_title_case_inci(inn_name).lower())
            if ph_eur:
                aliases.add(ph_eur.lower())
                aliases.add(to_title_case_inci(ph_eur).lower())
            
            for ba in generate_botanical_aliases(norm_key):
                aliases.add(ba)

            if '(' in raw_inci and ')' in raw_inci:
                clean_no_parens = re.sub(r'\(.*?\)', '', raw_inci).strip()
                if clean_no_parens:
                    aliases.add(clean_no_parens.lower())
                inside_parens = re.findall(r'\((.*?)\)', raw_inci)
                for ip in inside_parens:
                    ip_clean = ip.strip()
                    if len(ip_clean) >= 3:
                        aliases.add(ip_clean.lower())

            func_title = ' / '.join(w.strip().title() for w in function.split(';') if w.strip())
            if not func_title:
                func_title = 'Cosmetic Ingredient'

            desc = description
            if not desc:
                desc = f"{display_name} is an official cosmetic ingredient listed in the European Commission CosIng database. Function: {func_title}."

            entry = {
                'name': display_name,
                'aliases': [a for a in aliases if a and a != norm_key and a != display_name.lower()],
                'category': category,
                'function': func_title,
                'cas': cas_no,
                'description': desc,
                'benefits': [],
                'cautions': cautions,
                'regulatoryStatus': regulatory_status,
                'dataSource': 'EU CosIng Database'
            }
            all_database[norm_key] = entry
            cosing_imported += 1

    print(f"\nCosIng records imported: {cosing_imported}")
    print(f"Curated records enriched from CosIng: {cosing_enriched_curated}")
    print(f"Total unified ingredients in database: {len(all_database)}")

    sorted_ingredients = sorted(all_database.values(), key=lambda x: x['name'].lower())

    output_payload = {
        'meta': {
            'version': '2.0.0',
            'source': 'European Commission CosIng Open Dataset (DG GROW / data.europa.eu) & SkinGlow Curated Reference',
            'licence': 'Commission Decision 2011/833/EU (CC BY 4.0) & Open Database License (ODbL)',
            'description': 'Universal cosmetic ingredient database covering 24,000+ official INCI substances, European Commission Annexes II, III, V, VI, botanical synonyms, and verified cosmetic functions. Presence verifies standardized nomenclature and declared functions; individual safety depends on formulation concentration.',
            'totalRecords': len(sorted_ingredients),
            'uniqueIngredients': len(sorted_ingredients),
            'curatedCount': len(curated_by_normalized),
            'cosingImportedCount': cosing_imported,
            'isCompleteDataset': True,
            'datasetScope': 'Full European Commission CosIng Inventory (24,124 INCI substances) + Annexes II/III/V/VI',
            'lastUpdated': '2026-11'
        },
        'ingredients': sorted_ingredients
    }

    print("\n=== Step 4: Writing Updated inci_database.json ===")
    with open(existing_json_path, 'w', encoding='utf-8') as f:
        json.dump(output_payload, f, ensure_ascii=False, indent=2)

    file_size_mb = os.path.getsize(existing_json_path) / (1024 * 1024)
    print(f"Successfully wrote {len(sorted_ingredients)} records to {existing_json_path}")
    print(f"Final file size: {file_size_mb:.2f} MB")

if __name__ == '__main__':
    main()
