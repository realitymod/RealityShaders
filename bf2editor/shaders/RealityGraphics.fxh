#line 2 "RealityGraphics.fxh"

/*
	Core graphics functions and definitions for Reality engine. This file contains shared shader code used across Project Reality: BF2 shaders, including fundamental graphics utilities, mathematical functions, and rendering constants that are essential for the engine's operation.
*/

#include "shaders/SettingsDefines.fxh"

#if !defined(REALITY_DEFINES)
	#define REALITY_DEFINES

	// We are using BFEditor
	#define _EDITOR_

	// 16x is more or less the modern GPU standard
	#define PR_MAX_ANISOTROPY 16

	#define PR_LIGHTMAP_SIZE_TERRAIN float4(1.0 / 512, 1.0 / 512, 512, 512)
	#define PR_LIGHTMAP_SIZE_OBJECTS float4(1.0 / 2048, 1.0 / 2048, 2048, 2048)

	#if !defined(PR_SHADOWMAP_SIZE)
		#define PR_SHADOWMAP_SIZE 1024.0
	#endif
	#define PR_SHADOWMAP_TEXEL (1.0 / PR_SHADOWMAP_SIZE)

	#define PR_HARDCODED_PARALLAX_BIAS 0.075

	/*
		Divide alpha-test threshold directly by 2 (127 / 2 = 64) for foliage/undergrowth instead of multiplying alpha by 2.0 in the pixel shaders.

		Keep PR_ALPHA_REF at 127 for non-foliage shaders (RaShader1Dif, RaShaderSTM, etc.).
	*/
	#if PR_ALPHA2MASK || PR_HASHED_ALPHA
		#define PR_ALPHA_REF 1
		#define PR_ALPHA_REF_LEAF 1
		#define PR_ALPHA_REF_UNDERGROWTH 1
	#else
		#define PR_ALPHA_REF 127
		#define PR_ALPHA_REF_LEAF 64
		#define PR_ALPHA_REF_UNDERGROWTH 64
	#endif

	/*
		D3DCMP_NEVER = 1,
		D3DCMP_LESS = 2,
		D3DCMP_EQUAL = 3,
		D3DCMP_LESSEQUAL = 4,
		D3DCMP_GREATER = 5,
		D3DCMP_NOTEQUAL = 6,
		D3DCMP_GREATEREQUAL = 7,
		D3DCMP_ALWAYS = 8,
	*/

	#define PR_ROAD_Y_BIAS 0.01

	// Project Reality's default Z-testing
	// We expose it here so it is easy to port over to reversed depth buffering
	#define PR_IS_REVERSED_Z 0
	#if PR_IS_REVERSED_Z
		#if defined(PR_LOG_DEPTH)
			#undef PR_LOG_DEPTH
		#endif
		#define PR_LOG_DEPTH 0

		#define PR_ZFUNC_NOEQUAL GREATER
		#define PR_ZFUNC_WITHEQUAL GREATEREQUAL
		#define PR_ZFUNC_INVERSE_NOEQUAL LESS

		#define PR_DEPTHBIAS_SHADOWMAP -0.00005
		#define PR_DEPTHBIAS_DEBUG 0.00001
		#define PR_DEPTHBIAS_ROAD 0.0001
		#define PR_DEPTHBIAS_ROAD_COMPILED 0.0001
		#define PR_DEPTHBIAS_SPLINE 0.0003

		// Used in shadow fetching
		#define PR_DEPTHBIAS_CLAMP 0.000001
		#define PR_DEPTHBIAS_OBJECT 0.003
		#define PR_SLOPESCALE_OBJECT 1.0

		#define PR_SLOPESCALE_SHADOWMAP -1.5
		#define PR_SLOPESCALE_ROAD 0.00001
	#else
		#define PR_ZFUNC_NOEQUAL LESS
		#define PR_ZFUNC_WITHEQUAL LESSEQUAL
		#define PR_ZFUNC_INVERSE_NOEQUAL GREATER

		#define PR_DEPTHBIAS_SHADOWMAP 0.00005
		#define PR_DEPTHBIAS_DEBUG -0.00001
		#define PR_DEPTHBIAS_ROAD -0.0001
		#define PR_DEPTHBIAS_ROAD_COMPILED -0.0001
		#define PR_DEPTHBIAS_SPLINE -0.0003

		// Used in shadow fetching
		#define PR_DEPTHBIAS_CLAMP 0.000001
		#define PR_DEPTHBIAS_OBJECT 0.003
		#define PR_SLOPESCALE_OBJECT 1.0

		#define PR_SLOPESCALE_SHADOWMAP 1.5
		#define PR_SLOPESCALE_ROAD -0.00001
	#endif

	// #define PR_PARALLAX
	// #define PR_LINEARLIGHTING
	// #define PR_TONEMAPPING

	/*
		PR_DEBUG_* Modes:

		0 - NONE
		1 - POSITION
		2 - DEPTH
		3 - NORMALS
		4 - OVERDRAW
		5 - WIREFRAME
	*/
	#define PR_DEBUG_MODE 0

	// PR_DEBUG switcher
	#if (PR_DEBUG_MODE == 1)
		#define PR_DEBUG_POSITION 1
	#elif (PR_DEBUG_MODE == 2)
		#define PR_DEBUG_DEPTH 1
	#elif (PR_DEBUG_MODE == 3)
		#define PR_DEBUG_NORMALS 1
	#elif (PR_DEBUG_MODE == 4)
		#define PR_DEBUG_OVERDRAW 1
	#elif (PR_DEBUG_MODE == 5)
		#define PR_DEBUG_WIREFRAME 1
	#endif

	#define PR_DEBUG_OVERDRAW_INTENSITY 0.08
	#define PR_DEBUG_OVERDRAW_RENDERSTATES \
		AlphaBlendEnable = TRUE; \
		SrcBlend = ONE; \
		DestBlend = ONE; \
		ZEnable = FALSE; \
		ZWriteEnable = FALSE;

	#define PR_DEBUG_OVERDRAW_COLOR_DEFAULT (float3(0.60, 0.45, 0.35) * PR_DEBUG_OVERDRAW_INTENSITY)     // warm muted clay
	#define PR_DEBUG_OVERDRAW_COLOR_TERRAIN (float3(0.55, 0.42, 0.25) * PR_DEBUG_OVERDRAW_INTENSITY)     // earthy ochre
	#define PR_DEBUG_OVERDRAW_COLOR_STATICMESH (float3(0.68, 0.44, 0.30) * PR_DEBUG_OVERDRAW_INTENSITY)  // warm terracotta
	#define PR_DEBUG_OVERDRAW_COLOR_BUNDLEDMESH (float3(0.42, 0.56, 0.72) * PR_DEBUG_OVERDRAW_INTENSITY) // soft steel blue
	#define PR_DEBUG_OVERDRAW_COLOR_SKINNEDMESH (float3(0.75, 0.46, 0.42) * PR_DEBUG_OVERDRAW_INTENSITY) // soft warm rose
	#define PR_DEBUG_OVERDRAW_COLOR_LEAF (float3(0.35, 0.68, 0.35) * PR_DEBUG_OVERDRAW_INTENSITY)        // soft green
	#define PR_DEBUG_OVERDRAW_COLOR_TRUNK (float3(0.52, 0.36, 0.22) * PR_DEBUG_OVERDRAW_INTENSITY)       // soft bark brown
	#define PR_DEBUG_OVERDRAW_COLOR_UNDERGROWTH (float3(0.48, 0.72, 0.30) * PR_DEBUG_OVERDRAW_INTENSITY) // soft grass green
	#define PR_DEBUG_OVERDRAW_COLOR_ROAD (float3(0.46, 0.46, 0.50) * PR_DEBUG_OVERDRAW_INTENSITY)        // soft asphalt gray
	#define PR_DEBUG_OVERDRAW_COLOR_WATER (float3(0.24, 0.54, 0.78) * PR_DEBUG_OVERDRAW_INTENSITY)       // soft ocean blue
	#define PR_DEBUG_OVERDRAW_COLOR_PARTICLE (float3(0.82, 0.58, 0.26) * PR_DEBUG_OVERDRAW_INTENSITY)    // warm amber
	#define PR_DEBUG_OVERDRAW_COLOR_SKY (float3(0.30, 0.48, 0.75) * PR_DEBUG_OVERDRAW_INTENSITY)         // soft sky blue
	#define PR_DEBUG_OVERDRAW_COLOR_DECAL (float3(0.62, 0.52, 0.38) * PR_DEBUG_OVERDRAW_INTENSITY)       // soft tan
	#define PR_DEBUG_OVERDRAW_COLOR_LIGHT (float3(0.85, 0.76, 0.32) * PR_DEBUG_OVERDRAW_INTENSITY)       // soft gold
	#define PR_DEBUG_OVERDRAW_COLOR_DEBUG (float3(0.65, 0.42, 0.72) * PR_DEBUG_OVERDRAW_INTENSITY)       // soft lavender
	#define PR_DEBUG_OVERDRAW_COLOR_SPLINE (float3(0.35, 0.72, 0.68) * PR_DEBUG_OVERDRAW_INTENSITY)      // soft teal

	float RGraphics_GetPi()
	{
		return acos(-1.0);
	}

	#define TEMPLATE_RGRAPHICS_DATA_CONV(DATA_TYPE, LENGTH) \
		DATA_TYPE RGraphics_ConvertUNORMtoSNORM_FLT##LENGTH(DATA_TYPE X) \
		{ \
			return (X * (DATA_TYPE)2.0) - (DATA_TYPE)1.0; \
		} \
		\
		DATA_TYPE RGraphics_ConvertSNORMtoUNORM_FLT##LENGTH(DATA_TYPE X) \
		{ \
			return (X * (DATA_TYPE)0.5) + (DATA_TYPE)0.5; \
		} \

	// Instantiate template over vector dimensions
	TEMPLATE_RGRAPHICS_DATA_CONV(float, 1)
	TEMPLATE_RGRAPHICS_DATA_CONV(float2, 2)
	TEMPLATE_RGRAPHICS_DATA_CONV(float3, 3)
	TEMPLATE_RGRAPHICS_DATA_CONV(float4, 4)

	/*
		http://extremelearning.com.au/unreasonable-effectiveness-of-quasirandom-sequences/
		https://pbr-book.org/4ed/Sampling_Algorithms/Sampling_Multidimensional_Functions
	*/

	float RGraphics_GetPhi(int D)
	{
		float X = 2.0;

		for (int i = 0; i < 10; i++)
		{
			X = pow(1.0 + X, 1.0 / (D + 1.0));
		}

		return X;
	}

#endif
