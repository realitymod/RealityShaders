
# RealityShaders

## About

*RealityShaders* is an HLSL shader overhaul for [Project Reality: Battlefield 2](https://www.realitymod.com/). *RealityShaders* introduces many graphical updates that did not make it into the Refactor 2 Engine.

*RealityShaders* also includes `.fxh` files that contain algorithms used in the collection.

## Features

- **Distance-Based Fog**: This fogging method eliminates "corner-peeking".
- **Dynamic Leaf Movement**: Phase-offset `sincos()` XZ wind sway produces more organic foliage motion on non-overgrowth leaves.
- **Fresnel Water Shading**: The water shader uses normalized Blinn-Phong lighting with Schlick Fresnel reflection and grazing-angle opacity.
- **Half-Lambert Lighting**: [Valve Software's](https://advances.realtimerendering.com/s2006/Mitchell-ShadingInValvsSourceEngine.pdf) smoother version of the Lambertian Term used in lighting.
- **Interpolated Shadow-Mapping**: Smoother, interpolated dynamic shadows on non-NVIDIA devices.
- **Logarithmic Depth Buffer**: Logarithmic depth buffering eliminates flickering within distant objects.
- **Modernized Post-Processing**: This shader package includes updated thermal and suppression effects.
- **Per-Pixel Shading**: Per-pixel shading allows sharper lighting, smoother fogging, and height-based undergrowth terrain blending.
- **Procedural Sampling**: No more visible texture repetition for water and off-map terrain.
- **Shader Debug Modes**: Built-in visualization modes (Position, Normals, Depth, Wireframe, and Overdraw) across 3D scene shaders in both `pr` and `bf2editor`.
- **Shader Model 3.0**: Shader Model 3.0 allows modders to add more graphical updates into the game.
- **Sharpened Filtering**: Support for 16x anisotropic filtering.
- **Updated BF2Editor Shaders**: The Shader Model 3.0 update allows BF2Editor to support updated dependencies, and Large Address Aware.

## Installation

1. Click on the green **`<> Code`** drop-down button and select **`Download ZIP`**.
2. Unpack the downloaded `RealityShaders-main.zip` file.
3. Locate your `\mods\pr` directory in your Project Reality: Battlefield 2 installation.
4. In the `\mods\pr` directory, create a backup of the `shaders_client.zip` file. Name the backup something like `shaders_client_backup.zip`
5. Open the original `shaders_client.zip` file.
6. Copy the files from the `\pr\shaders` folder of the unpacked zip file into `shaders_client.zip`.

## Debug Modes

All 3D scene shaders in both `pr/shaders` and `bf2editor/shaders` include toggleable debug modes configured in `RealityGraphics.fxh`. Each toggle defaults to `0` and only one mode should be enabled (`1`) at a time.

- **`PR_DEBUG_POSITION`**: Displays object positions in their respective coordinate spaces.
- **`PR_DEBUG_NORMALS`**: Displays surface normals in color form, using normal-map data on normal-mapped shaders and defaulting to `SNormToUNorm(float3(0.0, 0.0, 1.0))` on shaders without normals.
- **`PR_DEBUG_DEPTH`**: Visualizes object depth in grayscale color form (compatible with `PR_LOG_DEPTH`).
- **`PR_DEBUG_WIREFRAME`**: Renders geometry in wireframe mode (`FillMode = WIREFRAME`) using the same color-by-category output as `PR_DEBUG_OVERDRAW`.
- **`PR_DEBUG_OVERDRAW`**: Renders additively blended geometry (`PR_DEBUG_OVERDRAW_RENDERSTATES`) with depth test and depth write disabled, tinted by category via `PR_DEBUG_OVERDRAW_COLOR_*` and scaled by `PR_DEBUG_OVERDRAW_INTENSITY`.

## Coding Convention

### Shared Method From Header File

1. **File path**: `shared/common/RealityLib.fxh`
1. **Function name**: `Common_RealityLib_FunctionName()`
1. **Example**:  `shared/common/RealityLib.fxh` -> `Common_RealityLib_FunctionName()`

### ALLCAPS

**State parameters**:

    BlendOp = ADD;

**System semantics**:

    float4 SV_POSITION;

### ALL_CAPS

**Preprocessor definitions**:

    #define SHADER_VERSION

**Preprocessor macros**:

    #define EXAMPLE_MACRO()

**Preprocessor macro arguments**

    #define EXAMPLE_MACRO(EXAMPLE_ARG)

### _SnakeCase

**Uniform variables**:

    uniform float _Example

### SnakeCase

**Function arguments**:

    void Function(int ArgumentOne)

**Global variables**:

    static const float4 GlobalVariable = 1.0;
    void Function()
    {
        return GlobalVariable;
    }

**Local variables**:

    void Function()
    {
        float4 LocalVariable = 1.0;
        return LocalVariable;
    }

**Textures and samplers**:

    texture2D ExampleTex(...)
    sampler2D SampleExampleTex(...)

### SNAKE_Case

**`struct` datatypes**:

    struct APP2VS_Foobar { ... };
    struct VS2PS_Foobar { ... };
    struct PS2FB_Foobar { ... };
    struct PS2MRT_Foobar { ... };

**`VertexShader` and `PixelShader`**

    VertexShader = VS_Example(...);
    PixelShader = PS_Example(...);

## Acknowledgment

- [The Forgotten Hope Team](http://forgottenhope.warumdarum.de/)

    Major knowledge-base and inspiration.

- [Felix Westin](https://github.com/Fewes)

    - Consultation and for sharing his [test of features for Battlefield 2 graphics enhancements](https://github.com/Fewes/RealityShaders)
    - Bicubic lightmapping implementation

- [The Nations At War Team](https://www.moddb.com/mods/nations-at-war)

    Lt. Fred for testing and suggestions!
