defmodule Unity.Conversion.Decibel do
  @moduledoc """
  Nonlinear conversions for decibel, neper, bel, and related
  logarithmic scales.

  Each variant is parameterised by a reference level and whether the
  quantity is power-like (direct dB) or amplitude-like (half-dB, since
  power = amplitude²).

  """

  @watt 1.0
  @milliwatt 1.0e-3
  @kilowatt 1.0e3
  @femtowatt 1.0e-15
  @joule 1.0
  @swl_ref 1.0e-12
  @sil_ref 1.0e-12
  @volt 1.0
  @millivolt 1.0e-3
  @microvolt 1.0e-6
  @dbu_ref :math.sqrt(1.0e-3 * 600)
  @ampere 1.0
  @milliampere 1.0e-3
  @microampere 1.0e-6
  @spl_ref 20.0e-6
  @semitone :math.pow(2, 1 / 12)
  @log_semitone :math.log10(@semitone)
  @lambert 3183.098861837907

  # ── Core logarithmic scales ──────────────────────────────────────

  @doc "Decibel: 10^(x/10) (dimensionless power ratio)."
  def decibel_forward(x) do
    :math.pow(10, x / 10)
  end

  def decibel_inverse(r) do
    10 * :math.log10(r)
  end

  @doc "Bel: 10^x (dimensionless power ratio)."
  def bel_forward(x) do
    :math.pow(10, x)
  end

  def bel_inverse(r) do
    :math.log10(r)
  end

  @doc "Neper: e^x (dimensionless amplitude ratio)."
  def neper_forward(x) do
    :math.exp(x)
  end

  def neper_inverse(r) do
    :math.log(r)
  end

  @doc "Centineper: e^(x/100)."
  def centineper_forward(x) do
    :math.exp(x / 100)
  end

  def centineper_inverse(r) do
    100 * :math.log(r)
  end

  @doc "Neper (power): Np(2x), i.e. e^(2x) for power quantities."
  def neper_power_forward(x) do
    :math.exp(2 * x)
  end

  def neper_power_inverse(r) do
    :math.log(r) / 2
  end

  @doc "Decibel amplitude: 10^(x/20) (amplitude ratio)."
  def db_amplitude_forward(x) do
    :math.pow(10, x / 20)
  end

  def db_amplitude_inverse(r) do
    20 * :math.log10(r)
  end

  # ── Power-referenced dB (forward = 10^(x/10) * reference) ───────

  # dBW: reference = 1 W
  def dbw_forward(x) do
    :math.pow(10, x / 10) * @watt
  end

  def dbw_inverse(w) do
    10 * :math.log10(w / @watt)
  end

  # dBm / dBmW: reference = 1 mW
  def dbm_forward(x) do
    :math.pow(10, x / 10) * @milliwatt
  end

  def dbm_inverse(w) do
    10 * :math.log10(w / @milliwatt)
  end

  # dBk: reference = 1 kW
  def dbk_forward(x) do
    :math.pow(10, x / 10) * @kilowatt
  end

  def dbk_inverse(w) do
    10 * :math.log10(w / @kilowatt)
  end

  # dBf: reference = 1 fW
  def dbf_forward(x) do
    :math.pow(10, x / 10) * @femtowatt
  end

  def dbf_inverse(w) do
    10 * :math.log10(w / @femtowatt)
  end

  # dBJ: reference = 1 J (energy, same SI base as W·s but registered as power)
  def dbj_forward(x) do
    :math.pow(10, x / 10) * @joule
  end

  def dbj_inverse(j) do
    10 * :math.log10(j / @joule)
  end

  # dBSWL: reference = 1e-12 W (sound power level)
  def dbswl_forward(x) do
    :math.pow(10, x / 10) * @swl_ref
  end

  def dbswl_inverse(w) do
    10 * :math.log10(w / @swl_ref)
  end

  # dBSIL: reference = 1e-12 W/m² (sound intensity level)
  def dbsil_forward(x) do
    :math.pow(10, x / 10) * @sil_ref
  end

  def dbsil_inverse(i) do
    10 * :math.log10(i / @sil_ref)
  end

  # ── Amplitude-referenced dB (forward = 10^(x/20) * reference) ───

  # dBV: reference = 1 V
  def dbv_forward(x) do
    :math.pow(10, x / 20) * @volt
  end

  def dbv_inverse(v) do
    20 * :math.log10(v / @volt)
  end

  # dBmV: reference = 1 mV
  def dbmv_forward(x) do
    :math.pow(10, x / 20) * @millivolt
  end

  def dbmv_inverse(v) do
    20 * :math.log10(v / @millivolt)
  end

  # dBuV / dBμV: reference = 1 µV
  def dbuv_forward(x) do
    :math.pow(10, x / 20) * @microvolt
  end

  def dbuv_inverse(v) do
    20 * :math.log10(v / @microvolt)
  end

  # dBu: reference = sqrt(1 mW × 600 Ω) ≈ 0.7746 V
  def dbu_forward(x) do
    :math.pow(10, x / 20) * @dbu_ref
  end

  def dbu_inverse(v) do
    20 * :math.log10(v / @dbu_ref)
  end

  # dBA: reference = 1 A
  def dba_forward(x) do
    :math.pow(10, x / 20) * @ampere
  end

  def dba_inverse(a) do
    20 * :math.log10(a / @ampere)
  end

  # dBmA: reference = 1 mA
  def dbma_forward(x) do
    :math.pow(10, x / 20) * @milliampere
  end

  def dbma_inverse(a) do
    20 * :math.log10(a / @milliampere)
  end

  # dBuA / dBμA: reference = 1 µA
  def dbua_forward(x) do
    :math.pow(10, x / 20) * @microampere
  end

  def dbua_inverse(a) do
    20 * :math.log10(a / @microampere)
  end

  # dBSPL: reference = 20 µPa (sound pressure level)
  def dbspl_forward(x) do
    :math.pow(10, x / 20) * @spl_ref
  end

  def dbspl_inverse(pa) do
    20 * :math.log10(pa / @spl_ref)
  end

  # ── Musical cent ─────────────────────────────────────────────────

  # musicalcent: semitone^(x/100), where semitone = 2^(1/12)
  def musicalcent_forward(x) do
    :math.pow(@semitone, x / 100)
  end

  def musicalcent_inverse(r) do
    100 * :math.log10(r) / @log_semitone
  end

  # ── Bril (brightness) ───────────────────────────────────────────

  # bril: 2^(x - 100) lamberts (unit of luminance)
  # lambert = 1/π cd/cm² ≈ 3183.1 cd/m²
  def bril_forward(x) do
    :math.pow(2, x - 100) * @lambert
  end

  def bril_inverse(l) do
    :math.log2(l / @lambert) + 100
  end
end
