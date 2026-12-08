# Final Public-Release Sanitization & Verification Audit

**Sanitized Public Repository**: `C:\Users\arnav\OneDrive\Desktop\coe int proj\automotive-fault-recovery-soc-github-public`  
**Original Private Validated Tag**: `FINAL_VALIDATED_SOC_DEMO` (commit `50dd8bd` in original repo, preserved untouched)

---

## 1. Sanitization Actions Completed
1. **Excluded Restricted / Unclear-License Dataset Files**:
   - Removed `datasets/processed/technion_normal_motor.csv`, `technion_normal_motor.hex`, `technion_open_phase_fault.csv`, `technion_open_phase_fault.hex`.
   - Removed row-level Technion validation dumps `results/dataset_demo/technion_normal_validation.csv` and `technion_open_phase_validation.csv`.
   - Retained aggregate metrics (`audit_validation_summary.json`, `REAL_WORLD_DATASET_VALIDATION.md`), permitted Apache-2.0 **ESOGU-ML5EV** profiles (`esogu_*.csv/.hex`), and `scripts/acquire_datasets.py` + `scripts/dataset_adapter.py`.
2. **Graceful Missing-Technion Handling**:
   - Updated `dashboard/backend/dataset_app.py` (`/api/profiles` reports `available: true/false`; `_load_profile` returns actionable setup guidance) and `dashboard/frontend/dataset_dashboard.html` (disables missing Technion options with `[Run SETUP_DATASET_DEMO.bat to fetch]`), keeping ESOGU replay working out of the box.
   - Updated `dashboard/tests/test_dataset_demo.py` to test ESOGU unconditionally and check Technion CSVs only when present locally.
3. **Personal Information & Path Sanitization**:
   - Removed student USN (`1RV23EE003`), workstation hostname (`Saxenasaab`), and personal absolute paths (`C:\Users\arnav\...`, `E:\Xilinx_Vivado_2025\...`) across `29` text/report/script files while preserving author names (`Arnav Saxena`, `Aditya Chachan`), institution (`RV College of Engineering`), industry partner (`Greaves Electric Mobility`), and guide (`Dr. Suresh C`).

---

## 2. Verification Executed on Sanitized Public Snapshot
- **Fresh-Clone Python & Graceful-Missing Test**: Cloned into `%TEMP%\public_clone_test`; verified `pytest -k test_processed_datasets_and_provenance` **PASSED**, verified `dataset_app` `/api/profiles` marks ESOGU `available=True` and Technion `available=False`, and verified ESOGU `15lms` profile loads cleanly (`180` samples).
- **Full XSim Playback Scope Note**: Full Vivado XSim simulation (`xsim_live_bridge.py`) was **not** re-run inside `%TEMP%\public_clone_test` (because Vivado `.sim/` snapshots are excluded from Git and require running `SETUP_DATASET_DEMO.bat` after `subst V:`); full XSim playback (`14/14` browser acceptance, `9/9` regression testbenches, `3/3` pytest) was verified on the identical unmodified RTL in baseline `50dd8bd`.
- **Secrets, Personal Info & Artifact Scan**: `0` secrets, `0` `1RV23EE003` matches, `0` `Saxenasaab` matches, `0` `C:\Users\arnav` matches, `0` Technion CSV/HEX files tracked.

---

## 3. Safe GitHub Publication Migration Plan (Windows CMD)

Because the existing private GitHub repository (`https://github.com/arnavthisside/automotive-fault-recovery-soc.git`) already received the earlier `8d4483d` push (which included the 4 derived Technion CSV/HEX files and hostname metadata in its commit history), do **not** simply flip that repository to Public without purging those commits or replacing it cleanly:

- **Recommended Option A (Zero Force-Push Risk — Clean Public Portfolio Repo)**:
  Create a new empty **Public** repository on GitHub (e.g., `automotive-fault-recovery-soc-public` or rename the private one first to `automotive-fault-recovery-soc-private` in GitHub Settings -> General, then create a fresh `automotive-fault-recovery-soc` Public repo) and push this sanitized repository cleanly:
  ```cmd
  cd /d "C:\Users\arnav\OneDrive\Desktop\coe int proj\automotive-fault-recovery-soc-github-public"
  git remote add origin https://github.com/arnavthisside/automotive-fault-recovery-soc.git
  git push -u origin main
  git push origin v1.0.0-public
  ```
- **Option B (Keep Same URL via Explicit User-Approved Replace)**:
  Only if you explicitly choose to replace the private repo's `main` branch after backing up locally (`50dd8bd` & `8d4483d` are preserved locally), push `main` from `automotive-fault-recovery-soc-github-public` with explicit `--force-with-lease` before switching visibility to Public.
