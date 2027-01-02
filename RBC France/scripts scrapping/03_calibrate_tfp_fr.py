from pathlib import Path
import numpy as np
import pandas as pd

DATA_PATH = Path("data/processed/france_rbc_quarterly_levels.csv")


def hp_filter_cycle(y: np.ndarray, lamb: float = 1600.0) -> np.ndarray:
    n = len(y)
    d2 = np.zeros((n - 2, n))
    for i in range(n - 2):
        d2[i, i] = 1.0
        d2[i, i + 1] = -2.0
        d2[i, i + 2] = 1.0
    trend = np.linalg.solve(np.eye(n) + lamb * (d2.T @ d2), y)
    return y - trend


def fit_ar1(cycle: np.ndarray) -> tuple[float, float]:
    x = cycle[:-1]
    y = cycle[1:]
    rho = float((x @ y) / (x @ x))
    resid = y - rho * x
    sigma = float(np.sqrt((resid @ resid) / (len(resid) - 1)))
    return rho, sigma


def calibrate_sample(df: pd.DataFrame, label: str, alpha: float = 0.30, delta: float = 0.025) -> None:
    print(f"\n==================== {label} ({df.index[0]} -> {df.index[-1]}, N={len(df)}) ====================")

    # Ratios de long terme sur cet échantillon exact
    c_priv_y = (df["C_priv_nom"] / df["Y_nom"]).mean()
    g_y = (df["G_nom"] / df["Y_nom"]).mean()
    ifbcf_y = (df["I_fbcf_nom"] / df["Y_nom"]).mean()
    ifbc_y = (df["I_fbc_nom"] / df["Y_nom"]).mean()
    sl_raw = (df["D1_nom"] / (df["D1_nom"] + df["B2A3G_nom"])).mean()
    sl_adj = ((df["D1_nom"] / (df["D1_nom"] + df["B2A3G_nom"])) * (df["HW_total"] / df["HW_sal"])).mean()

    print(f"Ratios moyens : C_priv/Y={c_priv_y:.4f} | G/Y={g_y:.4f} | (C_priv+G)/Y={c_priv_y+g_y:.4f} "
          f"| FBCF/Y={ifbcf_y:.4f} | FBC/Y={ifbc_y:.4f}")
    print(f"Part capital  : brute={1-sl_raw:.4f} | ajustée(Gollin)={1-sl_adj:.4f}")

    # Inventaire permanent pour K_t (fin de période), K_prev = K_{t-1} (productif en t)
    I = df["I_fbcf_real"].to_numpy(dtype=float)
    Y = df["Y_real"].to_numpy(dtype=float)
    N = df["HW_total"].to_numpy(dtype=float)
    t_len = len(df)

    g_I = float(np.mean(np.diff(np.log(I))))
    g_Y = float(np.mean(np.diff(np.log(Y))))
    I0 = float(np.mean(I[:4]))
    K0 = I0 / (g_I + delta)

    K_prev = np.empty(t_len)
    K_end = np.empty(t_len)
    K_prev[0] = K0
    for t in range(t_len):
        K_end[t] = (1.0 - delta) * K_prev[t] + I[t]
        if t + 1 < t_len:
            K_prev[t + 1] = K_end[t]

    ky_ratio = K_prev / Y
    print(f"Croissance trim. moyenne : g_I={g_I:.5f} | g_Y={g_Y:.5f}")
    print(f"Ratio K/Y (trimestres)   : début={ky_ratio[0]:.2f} | milieu={ky_ratio[t_len//2]:.2f} | fin={ky_ratio[-1]:.2f} | moy={ky_ratio.mean():.2f}")

    for a in [0.30, 1.0 / 3.0]:
        log_A = np.log(Y) - a * np.log(K_prev) - (1.0 - a) * np.log(N)
        t_idx = np.arange(t_len, dtype=float)
        slope, intercept = np.polyfit(t_idx, log_A, 1)
        a_lin = log_A - (intercept + slope * t_idx)
        rho_lin, sig_lin = fit_ar1(a_lin)

        a_hp = hp_filter_cycle(log_A, lamb=1600.0)
        rho_hp, sig_hp = fit_ar1(a_hp)

        print(f"  [alpha={a:.4f}] Linéaire : rho_A={rho_lin:.4f}, sigma_A={sig_lin:.5f} ({100*sig_lin:.3f} %) | "
              f"HP(1600) diag : rho={rho_hp:.4f}, sigma={sig_hp:.5f}")


def main() -> None:
    df = pd.read_csv(DATA_PATH)
    df.index = pd.PeriodIndex(df["quarter"], freq="Q")
    df = df.drop(columns=["quarter"]).sort_index()

    df_pre = df[df.index <= pd.Period("2019Q4", freq="Q")].copy()
    calibrate_sample(df_pre, "RÉFÉRENCE PRÉ-COVID", alpha=0.30, delta=0.025)
    calibrate_sample(df, "ROBUSTESSE COMPLET (AVEC COVID)", alpha=0.30, delta=0.025)


if __name__ == "__main__":
    main()