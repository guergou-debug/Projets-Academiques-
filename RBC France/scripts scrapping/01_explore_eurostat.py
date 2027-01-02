import re
from pathlib import Path
import pandas as pd
import eurostat

RAW_DIR = Path("data/raw")
RAW_DIR.mkdir(parents=True, exist_ok=True)

QUARTER_PATTERN = re.compile(r"^\d{4}-?Q[1-4]$")


def fetch_france_table(dataset_code: str) -> pd.DataFrame:
    """Télécharge une table Eurostat et la restreint à la France (FR)."""
    try:
        df = eurostat.get_data_df(dataset_code, filter_pars={"geo": "FR"})
    except TypeError:
        # Compatibilité avec d'anciennes versions du package eurostat
        df = eurostat.get_data_df(dataset_code)

    # Normalise un éventuel en-tête de type "geo\TIME_PERIOD" en "geo"
    assert df is not None
    df.columns = [str(c).split("\\")[0] for c in df.columns]

    if "geo" in df.columns:
        df = df[df["geo"] == "FR"].copy()

    return df


def inspect_table(df: pd.DataFrame, name: str) -> None:
    print(f"\n=== {name} ===")
    print(f"Dimensions (FR) : {df.shape}")

    time_cols = sorted([c for c in df.columns if QUARTER_PATTERN.match(c)])
    meta_cols = [c for c in df.columns if c not in time_cols]

    print("Colonnes de métadonnées :", meta_cols)
    for col in meta_cols:
        vals = sorted(df[col].dropna().astype(str).unique().tolist())
        print(f"  - {col} ({len(vals)}) : {vals}")

    if time_cols:
        non_empty = [c for c in time_cols if df[c].notna().any()]
        if non_empty:
            print(f"Plage non vide (FR) : {non_empty[0]} -> {non_empty[-1]} ({len(non_empty)} trimestres)")
        else:
            print("Aucune valeur non vide détectée sur les colonnes trimestrielles.")


for code in ["namq_10_gdp", "namq_10_a10_e"]:
    df_fr = fetch_france_table(code)
    out_path = RAW_DIR / f"{code}_FR_raw.csv"
    df_fr.to_csv(out_path, index=False)
    print(f"Sauvegardé : {out_path}")
    inspect_table(df_fr, code)