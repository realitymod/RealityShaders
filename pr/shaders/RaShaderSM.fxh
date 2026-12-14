#line 2 "RaShaderSM.fxh"

/*
	This header file provides data structures and parameters for the RaShaderSM shader. It includes bone matrices, lighting parameters, material properties, and sampler definitions for skinned mesh rendering.
*/

#if !defined(_HEADERS_)
	#include "RaCommon.fxh"
#else
	#include "shaders/RaCommon.fxh"
#endif

// Fallback stuff
string DeprecationList[] =
{
	{ "hasnormalmap", "objspacenormalmap", "" },
	{ "usehemimap", "hasenvmap", "" },
	{ "hasshadow", "" },
	{ "hascolormapgloss", "" },
};

float4 ObjectSpaceCamPos;
float4 WorldSpaceCamPos;

int AlphaTestRef = 0;
bool DepthWrite = 1;
bool DoubleSided = 2;

float4 DiffuseColor;
float4 SpecularColor;
float SpecularPower;
float StaticGloss;
float4 Ambient;

float4 HemiMapSkyColor;
float HeightOverTerrain = 0;

float Reflectivity;

float4x3 MatBones[26];

Light Lights[1];

// Common SkinnedMesh samplers

#define CREATE_SAMPLER(SAMPLER_NAME, TEXTURE, ADDRESS) \
	sampler SAMPLER_NAME = sampler_state \
	{ \
		Texture = (TEXTURE); \
		MinFilter = LINEAR; \
		MagFilter = LINEAR; \
		MipFilter = LINEAR; \
		AddressU = ADDRESS; \
		AddressV = ADDRESS; \
		AddressW = ADDRESS; \
	}; \

texture HemiMap;
CREATE_SAMPLER(SampleHemiMap, HemiMap, CLAMP)

texture CubeMap;
CREATE_SAMPLER(SampleCubeMap, CubeMap, WRAP)

texture DiffuseMap;
CREATE_SAMPLER(SampleDiffuseMap, DiffuseMap, CLAMP)

texture NormalMap;
CREATE_SAMPLER(SampleNormalMap, NormalMap, CLAMP)
