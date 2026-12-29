# The Earth around an aircraft. The atmosphere comes from the package ISAtmosphere.

const GRAVITIES = ["wgs84", "inverse_square"]

"""
    Gravity(model = "wgs84")

The acceleration of gravity, in m/s², downwards.

- `"wgs84"` is the normal gravity of the WGS 84 ellipsoid. It depends on `altitude` in metres and `latitude` in
  radians, and includes the effect of the Earth's rotation. It is meant for altitudes up to about 20 km.
- `"inverse_square"` is 9.80665 at sea level and falls with the distance from the centre of a round Earth. It
  needs only `altitude`.

For a constant, use a [`Constant`](@ref).

Ports: inputs `altitude` and, for `"wgs84"`, `latitude`; output `g`.
"""
struct Gravity <: AbstractBlock
    model::Symbol
    function Gravity(model::AbstractString = "wgs84")
        model in GRAVITIES ||
            throw(ArgumentError("unknown model `$model`; use one of $(quoted_list(GRAVITIES))"))
        return new(Symbol(model))
    end
end
function inports(block::Gravity)
    block.model === :wgs84 ? (Port(:altitude; unit = "m"), Port(:latitude; unit = "rad")) :
    (Port(:altitude; unit = "m"),)
end
outports(::Gravity) = (Port(:g; unit = "m/s^2"),)

const EARTH_RADIUS_m = 6_356_766.0      # of the round Earth in standard atmospheres

# NIMA TR8350.2, World Geodetic System 1984, equations 4-1 and 4-3.
function normal_gravity(altitude_m, latitude_rad)
    equatorRadius_m, flattening, rotationRatio = 6_378_137.0, 1 / 298.257223563,
    0.00344978650684
    sineSquared = sin(latitude_rad)^2
    surface_mps2 = 9.7803253359 * (1 + 0.00193185265241sineSquared) /
                   sqrt(1 - 0.00669437999013sineSquared)
    return surface_mps2 * (1 -
            2 / equatorRadius_m *
            (1 + flattening + rotationRatio - 2flattening * sineSquared) * altitude_m +
            3 * (altitude_m / equatorRadius_m)^2)
end

function outputs!(y, block::Gravity, x, z, u, t)
    y[1][] = block.model === :wgs84 ? normal_gravity(u[1][], u[2][]) :
             9.80665 * (EARTH_RADIUS_m / (EARTH_RADIUS_m + u[1][]))^2
    return nothing
end

# The pressure at an altitude in a layer whose temperature changes by `slope_kpm`, from that at its base.
function layer_pressure(altitude_m, base_m, slope_kpm, base_k, base_pa)
    exponent_kpm = ISAtmosphere.g₀_m_s² / ISAtmosphere.R_M²_Ks²
    slope_kpm == 0 && return base_pa * exp(-exponent_kpm * (altitude_m - base_m) / base_k)
    return base_pa *
           (1 + slope_kpm * (altitude_m - base_m) / base_k)^(-exponent_kpm / slope_kpm)
end

# The layers above 20 km: where each begins, how its temperature changes with altitude, and the temperature
# and pressure at its base. From the U.S. Standard Atmosphere, 1976, table 4. Above the last one the
# temperature stays constant, so that it can never reach 0.
const UPPER_LAYERS = let
    bases_m = (20_000.0, 32_000.0, 47_000.0, 51_000.0, 71_000.0, 84_852.0)
    slopes_kpm = (0.001, 0.0028, 0.0, -0.0028, -0.002, 0.0)
    base_k, base_pa = ISAtmosphere.T_K(bases_m[1]), ISAtmosphere.p_Pa(bases_m[1])
    ntuple(length(bases_m)) do k
        if k > 1
            base_pa = layer_pressure(
                bases_m[k], bases_m[k - 1], slopes_kpm[k - 1], base_k, base_pa)
            base_k += slopes_kpm[k - 1] * (bases_m[k] - bases_m[k - 1])
        end
        (; base_m = bases_m[k], slope_kpm = slopes_kpm[k], base_k, base_pa)
    end
end

# Temperature (K) and pressure (Pa) of the standard atmosphere.
function standard_air(altitude_m)
    k = findlast(layer -> altitude_m > layer.base_m, UPPER_LAYERS)
    k === nothing && return ISAtmosphere.T_K(altitude_m), ISAtmosphere.p_Pa(altitude_m)
    (; base_m, slope_kpm, base_k, base_pa) = UPPER_LAYERS[k]
    return base_k + slope_kpm * (altitude_m - base_m),
    layer_pressure(altitude_m, base_m, slope_kpm, base_k, base_pa)
end

"""
    Atmosphere(; temperature_offset = 0.0)

The International Standard Atmosphere, up to an altitude of 84.8 km. `altitude` is in metres above sea level, and
can be a little below 0. It counts as geopotential altitude, which is 0.3 % less than the geometric one at 20 km
and 1.3 % less at 80 km. `temperature_offset` is added to the temperature at every altitude, for a hotter
or colder day: 15 for ISA + 15 °C. The pressure stays that of the standard atmosphere.

The numbers up to 20 km come from the package ISAtmosphere, by R. J. Verbeek. The layers above follow the U.S.
Standard Atmosphere, 1976.

Ports: input `altitude`; outputs `density` (kg/m³), `pressure` (Pa), `temperature` (K) and
`speed_of_sound` (m/s).
"""
struct Atmosphere <: AbstractBlock
    temperature_offset::Float64
end
Atmosphere(; temperature_offset::Real = 0.0) = Atmosphere(temperature_offset)
inports(::Atmosphere) = (Port(:altitude; unit = "m"),)
function outports(::Atmosphere)
    (Port(:density; unit = "kg/m^3"), Port(:pressure; unit = "Pa"),
        Port(:temperature; unit = "K"), Port(:speed_of_sound; unit = "m/s"))
end
function outputs!(y, block::Atmosphere, x, z, u, t)
    altitude_m = float(u[1][])
    standard_k, pressure_pa = standard_air(altitude_m)
    temperature_k = standard_k + block.temperature_offset
    y[1][] = ISAtmosphere.ρ_kg_m³(pressure_pa, temperature_k)
    y[2][], y[3][], y[4][] = pressure_pa, temperature_k, ISAtmosphere.a_m_s(temperature_k)
    return nothing
end

# The slope of the temperature changes at the tropopause and at the start of each layer above it.
condition_count(::Atmosphere) = 1 + length(UPPER_LAYERS)
function conditions!(on, ::Atmosphere, x, z, u, t)
    on[1] = u[1][] > ISAtmosphere.Hp_trop_m
    foreach(k -> on[k + 1] = u[1][] > UPPER_LAYERS[k].base_m, eachindex(UPPER_LAYERS))
end
