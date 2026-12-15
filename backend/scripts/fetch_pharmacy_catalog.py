"""Saves the medicines Lazz Pharma's public search finds to a private file, for the university demo.

It searches the generics doctors commonly prescribe, one page at a time with a pause between, and
keeps only what is needed to sell a medicine: brand, generic, strength, form, maker, price and
whether it is in stock. No pictures and no descriptions. It continues where it stopped, and gives
up at the first refusal instead of retrying.

The result belongs to the pharmacy. It stays in "pharmacy db/", which is kept out of git.

Usage:
    python backend/scripts/fetch_pharmacy_catalog.py
    python backend/scripts/fetch_pharmacy_catalog.py --limit 3
"""

import argparse
import json
import time
from pathlib import Path
from typing import Any

import httpx

SEARCH_URL = "https://client.lazzpharma.com/ProductArea/Product/Search"
PAGE_SIZE = 50  # What the shop's own search box asks for
MAX_PAGES = 6
PAUSE_SECONDS = 1.5
OUT = Path(__file__).resolve().parents[2] / "pharmacy db" / "lazz_catalog.jsonl"

GENERICS = """
paracetamol ibuprofen naproxen diclofenac aceclofenac ketorolac etoricoxib celecoxib indomethacin
meloxicam tramadol tapentadol baclofen tizanidine tolperisone cyclobenzaprine eperisone
colchicine allopurinol febuxostat omeprazole esomeprazole pantoprazole rabeprazole lansoprazole
dexlansoprazole vonoprazan famotidine ranitidine antacid sucralfate domperidone ondansetron
metoclopramide prochlorperazine palonosetron mebeverine tiemonium hyoscine drotaverine pinaverium
lactulose bisacodyl macrogol ispaghula loperamide racecadotril nitazoxanide saline zinc probiotic
ursodeoxycholic pancreatin simethicone amoxicillin clavulanic flucloxacillin cefixime cefuroxime
cephradine cefadroxil ceftriaxone cefpodoxime cefdinir cefaclor azithromycin clarithromycin
erythromycin doxycycline tetracycline minocycline ciprofloxacin levofloxacin moxifloxacin
gatifloxacin ofloxacin metronidazole secnidazole tinidazole nitrofurantoin fosfomycin
cotrimoxazole linezolid clindamycin rifaximin meropenem phenoxymethylpenicillin albendazole
mebendazole ivermectin levamisole fluconazole itraconazole terbinafine clotrimazole miconazole
ketoconazole luliconazole nystatin griseofulvin acyclovir valacyclovir famciclovir oseltamivir
entecavir tenofovir hydroxychloroquine permethrin cetirizine levocetirizine fexofenadine
loratadine desloratadine rupatadine bilastine ebastine chlorpheniramine promethazine
hydroxyzine ketotifen montelukast salbutamol levosalbutamol salmeterol fluticasone formoterol
budesonide beclomethasone ipratropium tiotropium theophylline doxophylline ambroxol bromhexine
dextromethorphan guaifenesin acetylcysteine oxymetazoline xylometazoline mometasone azelastine
amlodipine cilnidipine nifedipine losartan olmesartan valsartan telmisartan candesartan
irbesartan ramipril enalapril lisinopril perindopril bisoprolol atenolol metoprolol nebivolol
carvedilol propranolol hydrochlorothiazide indapamide furosemide torsemide spironolactone
prazosin nitroglycerin isosorbide ivabradine ranolazine trimetazidine aspirin clopidogrel
ticagrelor prasugrel rivaroxaban apixaban warfarin enoxaparin atorvastatin rosuvastatin
simvastatin fenofibrate ezetimibe digoxin amiodarone metformin gliclazide glimepiride
glibenclamide sitagliptin vildagliptin linagliptin empagliflozin dapagliflozin pioglitazone
insulin semaglutide levothyroxine carbimazole propylthiouracil prednisolone methylprednisolone
dexamethasone deflazacort hydrocortisone betamethasone clobetasol triamcinolone tacrolimus
calcium cholecalciferol alendronate ibandronic iron folic ferrous cyanocobalamin mecobalamin
multivitamin ascorbic magnesium potassium amitriptyline nortriptyline sertraline escitalopram
fluoxetine paroxetine mirtazapine venlafaxine duloxetine clonazepam diazepam bromazepam
alprazolam midazolam zolpidem quetiapine olanzapine risperidone aripiprazole haloperidol
lithium valproate carbamazepine oxcarbazepine levetiracetam lamotrigine topiramate phenobarbital
phenytoin gabapentin pregabalin flunarizine sumatriptan pizotifen betahistine cinnarizine
donepezil levodopa pramipexole trihexyphenidyl procyclidine tamsulosin silodosin finasteride
dutasteride solifenacin mirabegron tolterodine sildenafil tadalafil progesterone norethisterone
dydrogesterone estradiol letrozole clomiphene cabergoline tranexamic misoprostol
levonorgestrel drospirenone adapalene tretinoin benzoyl isotretinoin mupirocin fusidic
silver calamine urea salicylic povidone chlorhexidine timolol latanoprost brimonidine
dorzolamide tobramycin olopatadine carboxymethylcellulose cyclosporine methotrexate
sulfasalazine azathioprine mycophenolate
""".split()

# Prescriptions here mostly name the brand, so the common ones are searched by name as well
BRANDS = """
napa ace renova fast xpa seclo losectil sergel maxpro nexum esonix pantonix finix rabeca
famotack neotack antacid entacyd gaviscon omidon motigut emistat algin visceralgin butapan
fimoxyl moxacil fimoxyclav moxaclav cefotil kilbac cef-3 zimax azithrocin tridosil ciprocin
neofloxin levox evo moxaclav flagyl filmet amodis nitrin doxicap flugal lucan-r fenadin fexo
alatrol atrizin rupa bilastin histacin deslor monas montene provair odmon ventolin azmasol
sultolin bexitrol ticamet budicort doxiva ambrox mucolyt tofen tomephen adovas antazol
osartil angilock cardipin amdocal amlovas bizoran olmecar telmicard bisocor betaloc tenoloc
indever lasix frusin fusid nidocard angised ecosprin clopid anclog atova rosuva comet met
glucomet secrin dimerol diamicron amaryl galvus januvia jardiance empa linatab lantus novomix
humalog mixtard thyrox thyrin cortan deltason medrol oradexon calbo calboral ostocal d-rise
bonviva feofol zif neurob neurobion bextram filwel aristovit ceevit sedil rivotril pase disopan
tryptin amilin nexcital seropam setra zolium laxyl frenxit quiet neurolep epilim valex tegretol
nervalin pregaba neurolin sumavel migranil mig stugeron vertina uromax tamlosin prostacin
dysmen tory naprosyn clofenac voltalin rolac etorix beklo myolax tizadin flexi
dermasol betnovate nebanol bactrocin fungidal lulizol viodin burna scabex lorix
orsaline smc tetrasol peglax avolac duphaston normens femicon emcon dexpanol
""".split()


# A search gives a few results only, so brands with many versions need each version named
VARIANTS = [
    line.strip()
    for line in """
napa extra
napa extend
napa one
napa rapid
ace plus
ace xr
renova xr
fast plus
seclo 20
sergel 20
sergel 40
maxpro 20
maxpro 40
nexum 20
pantonix 20
pantonix 40
finix 20
losectil 20
esonix 20
fimoxyl 500
fimoxyclav 625
moxaclav 625
cef-3 200
tryptin
monas 10
montene 10
alatrol
fenadin 120
telfast
osartil 50
angilock 50
amdocal 5
camlodin 5
bizoran
rosuva 10
atova 10
ecosprin 75
clopid 75
comet 500
galvus met
linatab
jardian
diamicron mr
rivotril
tryptanol
neuro b
calbo d
coralcal d
filwel gold
bextram gold
zinc b
orsaline n
""".splitlines()
    if line.strip()
]


def to_product(row: dict[str, Any], searched: str) -> dict[str, Any]:
    return {
        "source_id": row["Id"],
        "name": row.get("Name"),
        "generic_name": row.get("GenericName"),
        "strength": row.get("Strength"),
        "form": row.get("Type"),
        "manufacturer": row.get("SupplierName"),
        "price_bdt": row.get("UnitSalePrice"),
        "in_stock": (row.get("TotalStock") or 0) > 0,
        "searched": searched,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Save the pharmacy's public medicine list")
    parser.add_argument("--limit", type=int, default=10_000, help="Names to search")
    args = parser.parse_args()

    OUT.parent.mkdir(exist_ok=True)
    progress_file = OUT.with_suffix(".progress.json")
    done: list[str] = json.loads(progress_file.read_text()) if progress_file.exists() else []
    saved = set()
    if OUT.exists():
        with OUT.open(encoding="utf-8") as existing:
            saved = {json.loads(line)["source_id"] for line in existing}

    with httpx.Client(timeout=60) as http, OUT.open("a", encoding="utf-8") as out:
        for generic in list(dict.fromkeys(GENERICS + BRANDS + VARIANTS))[: args.limit]:
            if generic in done:
                continue
            found = 0
            for page in range(1, MAX_PAGES + 1):
                response = http.post(
                    SEARCH_URL,
                    json={"PageNumber": page, "PageSize": PAGE_SIZE, "Query": [generic]},
                )
                if response.status_code != 200:
                    raise SystemExit(f"[STOPPED] {generic} page {page}: {response.status_code}")
                body = response.json()
                if body.get("IsError"):
                    raise SystemExit(f"[STOPPED] {generic} page {page}: the shop refused")
                rows = body.get("Data") or []
                fresh = [r for r in rows if r["Id"] not in saved]
                for row in fresh:
                    saved.add(row["Id"])
                    out.write(json.dumps(to_product(row, generic), ensure_ascii=False) + "\n")
                out.flush()
                found += len(rows)
                time.sleep(PAUSE_SECONDS)
                # A short page is the last one, and a page with nothing new means it repeats
                if len(rows) < PAGE_SIZE or not fresh:
                    break
            done.append(generic)
            progress_file.write_text(json.dumps(done))
            print(f"{generic}: {found} found, {len(saved)} saved in all", flush=True)
    print("[DONE]", flush=True)


if __name__ == "__main__":
    main()
