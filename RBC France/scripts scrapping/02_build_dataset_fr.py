import re
from pathlib import Path
import numpy as np
import pandas as pd

RAW_DIR = Path("data/raw")
OUT_DIR = Path("data/processed")
OUT_DIR.mkdir(parents=True, exist_ok=True)

QUARTER_RE = re.compile(r"^\d{4}-?Q[1-4]$")


def load_raw(filename: str) -> pd.DataFrame:
    df = pd.read_csv(RAW_DIR / filename)
    df.columns = [str(c).split("\\")[0] for c in df.columns]
    return df


def extract_series(df: pd.DataFrame, filters: dict, label: str) -> pd.Series:
    mask = pd.Series(True, index=df.index)
    for col, val in filters.items():
        mask &= df[col].astype(str) == str(val)
    sub = df.loc[mask]
    if len(sub) != 1:
        raise ValueError(f"[{label}] attendu 1 ligne pour {filters}, trouvé {len(sub)}")

    tcols = sorted([c for c in df.columns if QUARTER_RE.match(c)])
    vals = pd.to_numeric(sub.iloc[0][tcols], errors="coerce")
    idx = pd.PeriodIndex([c.replace("-", "") for c in tcols], freq="Q")
    return pd.Series(vals.to_numpy(dtype=float), index=idx, name=label)


def has_exact_series(df: pd.DataFrame, filters: dict) -> bool:
    mask = pd.Series(True, index=df.index)
    for col, val in filters.items():
        mask &= df[col].astype(str) == str(val)
    return int(mask.sum()) == 1


def hp_filter(y: pd.Series, lamb: float = 1600.0) -> tuple[pd.Series, pd.Series]:
    yv = y.to_numpy(dtype=float)
    n = len(yv)
    d2 = np.zeros((n - 2, n))
    for i in range(n - 2):
        d2[i, i] = 1.0
        d2[i, i + 1] = -2.0
        d2[i, i + 2] = 1.0
    trend = np.linalg.solve(np.eye(n) + lamb * (d2.T @ d2), yv)
    cycle = yv - trend
    return pd.Series(trend, index=y.index), pd.Series(cycle, index=y.index)


def compute_stylized_facts(
    df: pd.DataFrame, specs: list[tuple[str, str, bool]], lamb: float = 1600.0
) -> pd.DataFrame:
    cycles = {}
    for col, _, use_log in specs:
        s = df[col].dropna()
        y = np.log(s) if use_log else s
        _, c = hp_filter(y, lamb=lamb)
        cycles[col] = c * 100.0 if use_log else c

    c_gdp = cycles["Y_real"]
    sd_gdp = c_gdp.std(ddof=1)

    rows = []
    for col, label, use_log in specs:
        c = cycles[col]
        aligned = pd.concat([c, c_gdp], axis=1, keys=["x", "y"]).dropna()
        sd_x = aligned["x"].std(ddof=1)
        rel_vol = (sd_x / sd_gdp) if use_log else np.nan
        corr_y = aligned["x"].corr(aligned["y"])
        ac1 = aligned["x"].autocorr(lag=1)
        rows.append({
            "Variable": label,
            "Code": col,
            "Transform": "log-HP" if use_log else "niveau-HP",
            "N": len(aligned),
            "Ecart_type": round(sd_x, 3),
            "Vol_rel": round(rel_vol, 3) if pd.notna(rel_vol) else np.nan,
            "Corr_PIB": round(corr_y, 3),
            "Autocorr_1": round(ac1, 3),
        })
    return pd.DataFrame(rows)


def main() -> None:
    gdp = load_raw("namq_10_gdp_FR_raw.csv")
    emp = load_raw("namq_10_a10_e_FR_raw.csv")

    series = {}

    # 1. Volumes chaînés (CLV20_MEUR, SCA)
    for label, item in [
        ("Y_real", "B1GQ"),
        ("C_priv_real", "P31_S14_S15"),
        ("C_tot_real", "P3"),
        ("G_real", "P3_S13"),
        ("I_fbcf_real", "P51G"),
        ("I_fbc_real", "P5G"),
        ("X_real", "P6"),
        ("M_real", "P7"),
    ]:
        series[label] = extract_series(
            gdp, {"unit": "CLV20_MEUR", "s_adj": "SCA", "na_item": item}, label
        )

    # 2. Valeurs courantes — optique dépenses (CP_MEUR, SCA)
    for label, item in [
        ("Y_nom", "B1GQ"),
        ("C_priv_nom", "P31_S14_S15"),
        ("G_nom", "P3_S13"),
        ("I_fbcf_nom", "P51G"),
        ("I_fbc_nom", "P5G"),
        ("X_nom", "P6"),
        ("M_nom", "P7"),
    ]:
        series[label] = extract_series(
            gdp, {"unit": "CP_MEUR", "s_adj": "SCA", "na_item": item}, label
        )

    # 3. Valeurs courantes — optique revenus (CP_MEUR, SA ; SCA non publié)
    for label, item in [
        ("D1_nom", "D1"),
        ("B2A3G_nom", "B2A3G"),
        ("D2X3_nom", "D2X3"),
    ]:
        series[label] = extract_series(
            gdp, {"unit": "CP_MEUR", "s_adj": "SA", "na_item": item}, label
        )

    # 4. Déflateur implicite du PIB (PD20_EUR, SCA)
    series["P_Y"] = extract_series(
        gdp, {"unit": "PD20_EUR", "s_adj": "SCA", "na_item": "B1GQ"}, "P_Y"
    )

    # 5. Heures travaillées (SCA) et emploi en personnes (SA ; SCA non publié)
    for label, na_item, unit, sadj in [
        ("HW_total", "EMP_DC", "THS_HW", "SCA"),
        ("HW_sal", "SAL_DC", "THS_HW", "SCA"),
        ("EMP_total", "EMP_DC", "THS_PER", "SA"),
        ("EMP_sal", "SAL_DC", "THS_PER", "SA"),
    ]:
        series[label] = extract_series(
            emp,
            {"nace_r2": "TOTAL", "s_adj": sadj, "na_item": na_item, "unit": unit},
            label,
        )

    df = pd.DataFrame(series).sort_index()

    print("=== 1. COUVERTURE PAR SÉRIE ===")
    for col in df.columns:
        valid = df[col].dropna()
        print(f"{col:14s}: {valid.index[0]} -> {valid.index[-1]} (N={len(valid)})")

    df_common = df.dropna().copy()
    expected = pd.period_range(df_common.index[0], df_common.index[-1], freq="Q")
    contiguous = len(df_common) == len(expected)
    print("\n=== 2. FENÊTRE COMMUNE ===")
    print(f"Plage : {df_common.index[0]} -> {df_common.index[-1]} | N={len(df_common)} | Contiguë={contiguous}")

    # Variables dérivées
    df_common["TB_pct_GDP"] = 100.0 * (df_common["X_nom"] - df_common["M_nom"]) / df_common["Y_nom"]
    # EUR constants 2020 par heure : (M€ * 1000) / (milliers d'heures * déflateur/100)
    df_common["w_real_hr"] = (df_common["D1_nom"] * 1000.0) / (df_common["HW_sal"] * (df_common["P_Y"] / 100.0))
    df_common["prod_hr_real"] = (df_common["Y_real"] * 1000.0) / df_common["HW_total"]

    # Contrôles comptables et cohérence SA vs SCA
    print("\n=== 3. CONTRÔLES COMPTABLES, UNITÉS ET SA vs SCA ===")
    err_nom_exp = (
        df_common["C_priv_nom"] + df_common["G_nom"] + df_common["I_fbc_nom"]
        + df_common["X_nom"] - df_common["M_nom"] - df_common["Y_nom"]
    )
    print(f"Écart max dépenses (CP_MEUR, SCA)        : {err_nom_exp.abs().max():.2f} M€ "
          f"({(100 * err_nom_exp.abs() / df_common['Y_nom']).max():.4f} % du PIB)")

    err_nom_inc_sca = (
        df_common["D1_nom"] + df_common["B2A3G_nom"] + df_common["D2X3_nom"] - df_common["Y_nom"]
    )
    print(f"Écart max revenus(SA) vs Y_nom(SCA)      : {err_nom_inc_sca.abs().max():.2f} M€ "
          f"({(100 * err_nom_inc_sca.abs() / df_common['Y_nom']).max():.4f} % du PIB)")

    if has_exact_series(gdp, {"unit": "CP_MEUR", "s_adj": "SA", "na_item": "B1GQ"}):
        y_nom_sa = extract_series(
            gdp, {"unit": "CP_MEUR", "s_adj": "SA", "na_item": "B1GQ"}, "Y_nom_SA"
        ).reindex(df_common.index)
        err_sa_sca = (y_nom_sa - df_common["Y_nom"]).abs()
        err_inc_sa = (
            df_common["D1_nom"] + df_common["B2A3G_nom"] + df_common["D2X3_nom"] - y_nom_sa
        ).abs()
        print(f"Écart max Y_nom(SA) vs Y_nom(SCA)        : {err_sa_sca.max():.2f} M€ "
              f"({(100 * err_sa_sca / df_common['Y_nom']).max():.4f} % du PIB)")
        print(f"Écart max revenus(SA) vs Y_nom(SA)       : {err_inc_sa.max():.2f} M€ "
              f"({(100 * err_inc_sa / y_nom_sa).max():.4f} % du PIB)")

    y_rebuilt = df_common["Y_nom"] / (df_common["P_Y"] / 100.0)
    err_def = (y_rebuilt - df_common["Y_real"]).abs() / df_common["Y_real"]
    print(f"Écart max PIB réel vs Y_nom/(P_Y/100)    : {100 * err_def.max():.4f} %")

    err_clv_2020 = (
        df_common.loc[df_common.index.year == 2020, "C_priv_real"] # type: ignore
        + df_common.loc[df_common.index.year == 2020, "G_real"] # type: ignore
        + df_common.loc[df_common.index.year == 2020, "I_fbc_real"] # type: ignore
        + df_common.loc[df_common.index.year == 2020, "X_real"] # type: ignore
        - df_common.loc[df_common.index.year == 2020, "M_real"] # type: ignore
        - df_common.loc[df_common.index.year == 2020, "Y_real"] # type: ignore
    ).abs().max()
    print(f"Écart max additivité volumes en 2020     : {err_clv_2020:.2f} M€")
    print(f"Moyenne w_real_hr (EUR 2020 / heure)     : {df_common['w_real_hr'].mean():.2f}")
    print(f"Moyenne prod_hr_real (EUR 2020 / heure)  : {df_common['prod_hr_real'].mean():.2f}")

    # Ratios de long terme (indicateurs pour la calibration)
    print("\n=== 4. RATIOS DE LONG TERME (MOYENNES SUR LA FENÊTRE COMMUNE) ===")
    c_y = (df_common["C_priv_nom"] / df_common["Y_nom"]).mean()
    g_y = (df_common["G_nom"] / df_common["Y_nom"]).mean()
    ifbcf_y = (df_common["I_fbcf_nom"] / df_common["Y_nom"]).mean()
    ifbc_y = (df_common["I_fbc_nom"] / df_common["Y_nom"]).mean()
    tb_y = ((df_common["X_nom"] - df_common["M_nom"]) / df_common["Y_nom"]).mean()
    sl_raw_gdp = (df_common["D1_nom"] / df_common["Y_nom"]).mean()
    sl_fc_raw = (df_common["D1_nom"] / (df_common["D1_nom"] + df_common["B2A3G_nom"])).mean()
    sl_fc_adj = (
        (df_common["D1_nom"] / (df_common["D1_nom"] + df_common["B2A3G_nom"]))
        * (df_common["HW_total"] / df_common["HW_sal"])
    ).mean()

    print(f"C_priv / Y (nominal)            : {c_y:.4f}")
    print(f"G / Y (nominal)                 : {g_y:.4f}")
    print(f"FBCF / Y (nominal)              : {ifbcf_y:.4f}")
    print(f"FBC / Y (nominal)               : {ifbc_y:.4f}")
    print(f"(X - M) / Y (nominal)           : {tb_y:.4f}")
    print(f"Part D1 / PIB                   : {sl_raw_gdp:.4f}")
    print(f"Part D1 / (D1+B2A3G) brute      : {sl_fc_raw:.4f}")
    print(f"Part travail ajustée (Gollin)   : {sl_fc_adj:.4f}  => alpha implicite ~ {1 - sl_fc_adj:.4f}")

    # Faits stylisés (HP lambda = 1600)
    specs = [
        ("Y_real", "PIB réel (Y)", True),
        ("C_priv_real", "Consommation ménages (C)", True),
        ("I_fbcf_real", "FBCF (I)", True),
        ("G_real", "Dépenses publiques (G)", True),
        ("HW_total", "Heures travaillées (N)", True),
        ("EMP_total", "Emploi en personnes", True),
        ("w_real_hr", "Salaire réel horaire (w)", True),
        ("prod_hr_real", "Productivité horaire (Y/N)", True),
        ("I_fbc_real", "FBC (incl. stocks)", True),
        ("X_real", "Exportations (X)", True),
        ("M_real", "Importations (M)", True),
        ("TB_pct_GDP", "Solde commercial (% PIB)", False),
    ]

    sf_full = compute_stylized_facts(df_common, specs, lamb=1600.0)
    df_precovid = df_common[df_common.index <= pd.Period("2019Q4", freq="Q")].copy()
    sf_pre = compute_stylized_facts(df_precovid, specs, lamb=1600.0)

    print(f"\n=== 5A. FAITS STYLISÉS — COMPLET ({df_common.index[0]} -> {df_common.index[-1]}) ===")
    print(sf_full.to_string(index=False))

    print(f"\n=== 5B. FAITS STYLISÉS — PRÉ-COVID ({df_precovid.index[0]} -> {df_precovid.index[-1]}) ===")
    print(sf_pre.to_string(index=False))

    df_common.to_csv(OUT_DIR / "france_rbc_quarterly_levels.csv", index_label="quarter")
    sf_full.to_csv(OUT_DIR / "france_rbc_stylized_facts_full.csv", index=False)
    sf_pre.to_csv(OUT_DIR / "france_rbc_stylized_facts_precovid.csv", index=False)
    print(f"\nFichiers enregistrés dans : {OUT_DIR.resolve()}")


if __name__ == "__main__":
    main()