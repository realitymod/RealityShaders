#line 2 "RaShaderBM.fx"

/*
	This shader renders lighting for bundled mesh (dynamic, non-human objects) and calculates world-space lighting with support for various features like normal mapping, GI maps, environment maps, UV animation, and shadow mapping. It handles bone-based animation and complex material properties.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "shared/RealityVertex.fxh"
	#include "shared/RealityPixel.fxh"
	#include "RaCommon.fxh"
	#include "RaDefines.fx"
	#include "RaShaderBM.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/shared/RealityVertex.fxh"
	#include "shaders/shared/RealityPixel.fxh"
	#include "shaders/RaCommon.fxh"
	#include "shaders/RaDefines.fx"
	#include "shaders/RaShaderBM.fxh"
#endif

// Dependencies and sanity checks

// Temp
#if !defined(_HASUVANIMATION_)
	#define _HASUVANIMATION_ 0
#endif
#if !defined(_HASNORMALMAP_)
	#define _HASNORMALMAP_ 0
#endif
#if !defined(_HASGIMAP_)
	#define _HASGIMAP_ 0
#endif
#if !defined(_HASENVMAP_)
	#define _HASENVMAP_ 0
#endif
#if !defined(_USEHEMIMAP_)
	#define _USEHEMIMAP_ 0
#endif
#if !defined(_HASSHADOW_)
	#define _HASSHADOW_ 0
#endif
#if !defined(_HASCOLORMAPGLOSS_)
	#define _HASCOLORMAPGLOSS_ 0
#endif
#if !defined(_HASDOT3ALPHATEST_)
	#define _HASDOT3ALPHATEST_ 0
#endif

// resolve illegal combo GI + ENVMAP
#if _HASGIMAP_ && _HASENVMAP_
	#define _HASENVMAP_ 0
#endif

#if _POINTLIGHT_
	// Disable these code portions for point lights
	#define _HASGIMAP_ 0
	#define _HASENVMAP_ 0
	#define _USEHEMIMAP_ 0
	#define _HASSHADOW_ 0
#endif

#undef _DEBUG_
// #define _DEBUG_
#if defined(_DEBUG_)
	#define _HASUVANIMATION_ 1
	#define _USEHEMIMAP_ 1
	#define _HASSHADOW_ 1
	#define _HASSHADOWOCCLUSION_ 1
	#define _HASNORMALMAP_ 1
	#define _HASGIMAP_ 1
#endif

struct APP2VS
{
	float4 Pos : POSITION;
	float3 Normal : NORMAL;
	float4 BlendIndices : BLENDINDICES;
	float2 TexDiffuse : TEXCOORD0;
	float2 TexUVRotCenter : TEXCOORD1;
	float3 Tan : TANGENT;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Tex0AndLightZW : TEXCOORD1; // .xy = Tex0; .zw = LightZW;

	#if _HASNORMALMAP_
		float3 WorldTangent : TEXCOORD2;
		float3 WorldBinormal : TEXCOORD3;
	#endif
	#if _HASSHADOWOCCLUSION_
		float4 WorldNormal : TEXCOORD4; // .xyz = WorldNormal; .w = OccLightW;
		float4 ShadowTex : TEXCOORD5; // .xyw = ShadowCoords.xyw; .z = OccLightZ;
	#else
		float3 WorldNormal : TEXCOORD4;
		#if _HASSHADOW_
			float3 ShadowTex : TEXCOORD5; // .xy = ShadowCoords.xy; .z = ShadowCoords.w;
		#endif
	#endif
	#if _HASCOCKPIT_
		float3 SkinLightDir : TEXCOORD6;
	#endif
};

struct PS2FB
{
	float4 Color : COLOR0;
	#if PR_LOG_DEPTH
		float Depth : DEPTH;
	#endif
};

struct LightColors
{
	float4 Diffuse;
	float4 Specular;
};

LightColors GetLightColors()
{
	LightColors Output = (LightColors)0.0;

	#if defined(_EDITOR_)
		Output.Diffuse = DiffuseColorAndAmbient;
		Output.Specular = SpecularColor;
	#else
		Output.Diffuse = Lights[0].color;
		Output.Specular = Lights[0].specularColor;
	#endif

	return Output;
}

float4x3 GetSkinnedWorldMatrix(APP2VS Input)
{
	int4 IndexVector = D3DCOLORtoUBYTE4(Input.BlendIndices);
	int IndexArray[4] = (int[4])IndexVector;
	return GeomBones[IndexArray[0]];
}

float3x3 GetSkinnedUVMatrix(APP2VS Input)
{
	int4 IndexVector = D3DCOLORtoUBYTE4(Input.BlendIndices);
	int IndexArray[4] = (int[4])IndexVector;
	return (float3x3)UserData.uvMatrix[IndexArray[3]];
}

float GetBinormalFlipping(APP2VS Input)
{
	return 1.0 + D3DCOLORtoUBYTE4(Input.BlendIndices)[2] * -2.0;
}

float4 GetUVRotation(APP2VS Input)
{
	// TODO: (ROD) Gotta rotate the tangent space as well as the uv
	float2 UV = mul(float3(Input.TexUVRotCenter * TexUnpack, 1.0), GetSkinnedUVMatrix(Input)).xy;
	return float4(UV.xy + (Input.TexDiffuse * TexUnpack), 0.0, 1.0);
}

float GetHemiLerp(float3 WorldPos, float3 WorldNormal)
{
	// LocalHeight scale, 1 for top and 0 for bottom
	float LocalHeight = (WorldPos.y - GeomBones[0][3][1]) * InvHemiHeightScale;
	float Offset = RGraphics_ConvertUNORMtoSNORM_FLT1(LocalHeight) + HeightOverTerrain;
	Offset = clamp(Offset, (1.0 - HeightOverTerrain) * -2.0, 0.8);
	return clamp(((WorldNormal.y + Offset) * 0.5) + 0.5, 0.0, 0.9);
}

VS2PS VS_BundledMesh(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	// Unpack object-space position
	float4 ObjectPos = Input.Pos * PosUnpack;
	// Unpack object-space tangent and normal
	float3 ObjectTangent = Input.Tan * NormalUnpack.x + NormalUnpack.y;
	float3 ObjectNormal = Input.Normal * NormalUnpack.x + NormalUnpack.y;
	// Create object-space TBN
	float3x3 ObjectTBN = RVertex_GetTangentBasis(ObjectTangent, ObjectNormal, GetBinormalFlipping(Input));

	// Get world-space data
	float4x3 SkinnedWorldMatrix = GetSkinnedWorldMatrix(Input);
	float4 WorldPos = float4(mul(ObjectPos, SkinnedWorldMatrix), 1.0);
	float3x3 WorldTBN = mul(ObjectTBN, (float3x3)SkinnedWorldMatrix);

	// Output HPos
	Output.HPos = mul(WorldPos, ViewProjection);

	// Output world-space data
	Output.Pos = float4(WorldPos.xyz, Output.HPos.w);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	#if _HASNORMALMAP_
		Output.WorldTangent = WorldTBN[0];
		Output.WorldBinormal = WorldTBN[1];
		Output.WorldNormal.xyz = WorldTBN[2];
	#else
		Output.WorldNormal.xyz = WorldTBN[2];
	#endif

	// Texture-space data
	#if _HASUVANIMATION_
		Output.Tex0AndLightZW.xy = GetUVRotation(Input); // pass-through rotate coords
	#else
		Output.Tex0AndLightZW.xy = Input.TexDiffuse * TexUnpack; // pass-through texcoord
	#endif
	#if _HASSHADOW_ || _HASSHADOWOCCLUSION_
		float2 LightZW = 0.0;
		float3 ShadowTex = Ra_GetMeshShadowProjection(WorldPos, LightZW, false);
		Output.Tex0AndLightZW.zw = LightZW;
		#if _HASSHADOWOCCLUSION_
			float2 OccLightZW = mul(WorldPos, ShadowOccProjMat).zw;
			Output.ShadowTex = float4(ShadowTex.xy, OccLightZW.x, ShadowTex.z);
			Output.WorldNormal.w = OccLightZW.y;
		#else
			Output.ShadowTex = ShadowTex;
		#endif
	#endif

	// Special data
	#if _HASCOCKPIT_
		Output.SkinLightDir = mul(-Lights[0].dir.xyz, SkinnedWorldMatrix);
	#endif

	return Output;
}

// NOTE: This returns un-normalized for point, because point needs to be attenuated.
float3 GetWorldLightVec(VS2PS Input, float3 WorldPos)
{
	#if _POINTLIGHT_
		return Lights[0].pos - WorldPos;
	#else
		#if _HASCOCKPIT_
			// Use skinned lighting vector to part to create static cockpit lighting
			float3 LightVec = Input.SkinLightDir;
		#else
			float3 LightVec = -Lights[0].dir;
		#endif
		return LightVec;
	#endif
}

PS2FB PS_BundledMesh(VS2PS Input)
{
	PS2FB Output = (PS2FB)0.0;

	LightColors LC = GetLightColors();

	/*
		World-space data
	*/

	float4 WorldPos = Input.Pos;
	float3 WorldLightVec = GetWorldLightVec(Input, WorldPos.xyz);
	float3 WorldLightDir = normalize(WorldLightVec);
	float3 WorldViewDir = normalize(WorldSpaceCamPos.xyz - WorldPos.xyz);
	float FogDistance = Ra_GetFogDistance(WorldPos, WorldSpaceCamPos);
	#if _HASNORMALMAP_
		// Transform from tangent-space to world-space
		float3x3 WorldTBN =
		{
			normalize(Input.WorldTangent),
			normalize(Input.WorldBinormal),
			normalize(Input.WorldNormal.xyz)
		};
		float4 NormalMap = tex2D(SampleNormalMap, Input.Tex0AndLightZW.xy);
		float3 WorldNormal = RGraphics_ConvertUNORMtoSNORM_FLT3(NormalMap.xyz);
		WorldNormal = normalize(mul(WorldNormal, WorldTBN));
	#else
		float3 WorldNormal = normalize(Input.WorldNormal.xyz);
	#endif

	/*
		Texture data
	*/

	// Get color texture data
	// We copy ColorMap to ColorTex to preserve original alpha data
	float4 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0AndLightZW.xy));
	float4 ColorTex = ColorMap;

	// Get shadow texture data
	float Shadow = 1.0;
	float ShadowOcc = 1.0;
	#if _HASSHADOW_ || _HASSHADOWOCCLUSION_
		#if _HASSHADOWOCCLUSION_
			float3 ShadowTex = Input.ShadowTex.xyw;
			#if _HASSHADOW_
				Shadow = RDepth_GetShadowFactor(SampleShadowMap, ShadowTex, Input.Tex0AndLightZW.zw);
			#endif
			ShadowOcc = RDepth_GetShadowFactor(SampleShadowOccluderMap, ShadowTex, float2(Input.ShadowTex.z, Input.WorldNormal.w));
		#else
			Shadow = RDepth_GetShadowFactor(SampleShadowMap, Input.ShadowTex, Input.Tex0AndLightZW.zw);
		#endif
	#endif

	/*
		Calculate diffuse + specular lighting
	*/

	// Prevents non-detailed bundledmesh from looking shiny
	#if _HASCOLORMAPGLOSS_
		float Gloss = ColorTex.a;
	#elif !_HASSTATICGLOSS_ && _HASNORMALMAP_
		float Gloss = NormalMap.a;
	#else
		float Gloss = 0.0;
	#endif

	#if _HASENVMAP_
		float3 Reflection = -reflect(WorldViewDir, WorldNormal);
		float3 EnvMapColor = RDirectXTK_SRGBToLinearEst(texCUBE(SampleCubeMap, Reflection)).rgb;
		ColorMap.rgb = lerp(ColorMap.rgb, EnvMapColor, Gloss / 4.0);
	#endif

	float HemiLight = 1.0;
	#if _POINTLIGHT_
		float3 Ambient = 0.0;
	#else
		#if _USEHEMIMAP_
			// GoundColor.a has an occlusion factor that we can use for static shadowing
			float2 HemiTex = RPixel_GetHemiTex(WorldPos.xyz, 0.0, HemiMapConstants.rgb, true);
			float4 HemiMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleHemiMap, HemiTex));
			float HemiLerp = GetHemiLerp(WorldPos.xyz, WorldNormal);
			float3 Ambient = lerp(HemiMap.rgb, HemiMapSkyColor.rgb, HemiLerp);
			// HemiLight = lerp(HemiMap.a, 1.0, saturate(HeightOverTerrain - 1.0));
		#else
			float3 Ambient = LC.Diffuse.a;
		#endif
	#endif

	#if _HASGIMAP_
		float4 GI = RDirectXTK_SRGBToLinearEst(tex2D(SampleGIMap, Input.Tex0AndLightZW.xy));
		float4 GI_TIS = GI; // M
		GI = (GI_TIS.a < 0.01) ? 1.0 : GI;
	#else
		float4 GI = 1.0;
	#endif

	#if _POINTLIGHT_
		float Attenuation = RPixel_GetLightAttenuation(WorldLightVec, Lights[0].attenuation);
	#else
		float Attenuation = 1.0;
	#endif

	RDirectXTK_ColorPair Light = RDirectXTK_ComputeLights(WorldNormal, WorldLightDir, WorldViewDir, SpecularPower);
	float TotalLights = Attenuation * (HemiLight * Shadow * ShadowOcc);
	float3 DiffuseRGB = (Light.Diffuse * LC.Diffuse.rgb) * TotalLights;
	float3 SpecularRGB = ((Light.Specular * Gloss) * LC.Specular.rgb) * TotalLights;

	#if _HASSTATICGLOSS_
		SpecularRGB = clamp(SpecularRGB, 0.0, StaticGloss.rgb);
	#endif

	// There is no Gloss map, so alpha means transparency
	#if _POINTLIGHT_ && !_HASCOLORMAPGLOSS_
		DiffuseRGB *= ColorTex.a;
	#endif

	float4 OutputColor = 1.0;
	OutputColor.rgb = RDirectXTK_CompositeLights(ColorMap.rgb, Ambient, DiffuseRGB, SpecularRGB) * GI.rgb;

	/*
		Calculate fogging and other occluders
	*/

	#if _POINTLIGHT_
		OutputColor.rgb *= Ra_GetFogValue(FogDistance) * Attenuation;
	#endif

	// Thermals
	if (Ra_IsTisActive())
	{
		#if _HASGIMAP_
			float Cold = lerp(0.43, 0.17, ColorTex.b);
			float Hot = 0.7;
			float Temp = lerp(Cold, Hot, GI_TIS.g);
			Temp = (GI_TIS.a < 0.01) ? Temp : Cold;
			OutputColor.rgb = float3(Temp, 1.0, 0.0);
		#else
			OutputColor.rgb = float3(lerp(0.64, 0.3, ColorTex.b), 1.0, 0.0); // M // 0.61, 0.25
		#endif
	}

	/*
		Calculate alpha transparency
	*/

	#if _HASENVMAP_
		float FresnelFactor = RDirectXTK_ComputeFresnelFactor(WorldNormal, WorldViewDir, 1.0);
		ColorMap.a = lerp(ColorMap.a, 1.0, FresnelFactor);
	#endif

	// Unaltered alpha should be 1.0 for debug reasons
	Output.Color.a = 1.0;

	#if _HASDOT3ALPHATEST_
		Output.Color.a = dot(ColorTex.rgb, 1.0);
	#else
		#if _HASCOLORMAPGLOSS_
			Output.Color.a = 1.0;
		#else
			Output.Color.a = ColorMap.a;
		#endif
	#endif

	#if _POINTLIGHT_
		Output.Color.a *= Attenuation;
	#endif

	Output.Color.rgb = OutputColor.rgb;
	Output.Color.a *= Transparency.a;
	#if !_POINTLIGHT_
		Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	#endif
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
}

struct VS2PS_Debug
{
	float4 HPos : POSITION;
	#if PR_DEBUG_POSITION
		float4 DebugPos : TEXCOORD0;
	#elif PR_DEBUG_DEPTH
		float DebugDepth : TEXCOORD0;
	#elif PR_DEBUG_NORMALS
		float4 DebugNormal : TEXCOORD0;
		#if _HASNORMALMAP_
			float3 DebugTangent : TEXCOORD1;
			float3 DebugBinormal : TEXCOORD2;
			float2 DebugTex0 : TEXCOORD3;
		#endif
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	Vertex Vtx = GetVertexData(Input);
	float4 ObjectPos = Input.Pos * PosUnpack;
	float4 WorldPos = float4(mul(ObjectPos, Vtx.SkinnedWorldMatrix), 1.0);
	Output.HPos = mul(WorldPos, ViewProjection);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = WorldPos.xyz;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		float3 ObjectNormal = Input.Normal * NormalUnpack.x + NormalUnpack.y;
		#if _HASNORMALMAP_
			float3 ObjectTangent = Input.Tan * NormalUnpack.x + NormalUnpack.y;
			float3x3 ObjectTBN = RVertex_GetTangentBasis(ObjectTangent, ObjectNormal, Vtx.BinormalFlipping);
			float3x3 WorldTBN = mul(ObjectTBN, (float3x3)Vtx.SkinnedWorldMatrix);
			Output.DebugTangent = WorldTBN[0];
			Output.DebugBinormal = WorldTBN[1];
			Output.DebugNormal.xyz = WorldTBN[2];
			#if _HASUVANIMATION_
				Output.DebugTex0 = GetUVRotation(Input, Vtx.SkinnedUVMatrix);
			#else
				Output.DebugTex0 = Input.TexDiffuse * TexUnpack;
			#endif
		#else
			Output.DebugNormal.xyz = mul(ObjectNormal, (float3x3)Vtx.SkinnedWorldMatrix);
		#endif
		#if PR_LOG_DEPTH
			Output.DebugNormal.w = LogDepth;
		#endif
	#endif

	return Output;
}

PS2FB PS_Debug(VS2PS_Debug Input)
{
	PS2FB Output = (PS2FB)0.0;

	#if PR_DEBUG_POSITION
		Output.Color = float4(Input.DebugPos.xyz, 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = RDepth_ApplyLogarithmicDepth(Input.DebugPos.w);
		#endif
	#elif PR_DEBUG_DEPTH
		float DepthColor = RDepth_ApplyLogarithmicDepth(Input.DebugDepth);
		Output.Color = float4(DepthColor.xxx, 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = DepthColor;
		#endif
	#elif PR_DEBUG_NORMALS
		#if _HASNORMALMAP_
			float3x3 WorldTBN =
			{
				normalize(Input.DebugTangent),
				normalize(Input.DebugBinormal),
				normalize(Input.DebugNormal.xyz)
			};
			float3 NormalMap = tex2D(SampleNormalMap, Input.DebugTex0).xyz;
			float3 WorldNormal = normalize(mul(RGraphics_ConvertUNORMtoSNORM_FLT3(NormalMap), WorldTBN));
		#else
			float3 WorldNormal = normalize(Input.DebugNormal.xyz);
		#endif
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(WorldNormal), 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = RDepth_ApplyLogarithmicDepth(Input.DebugNormal.w);
		#endif
	#elif PR_DEBUG_OVERDRAW || PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_BUNDLEDMESH, 1.0);
	#endif

	return Output;
}

technique Variable
{
	pass p0
	{
		#if defined(ENABLE_WIREFRAME)
			FillMode = WireFrame;
		#endif

		AlphaTestEnable = (AlphaTest);
		AlphaRef = (AlphaTestRef);

		#if _POINTLIGHT_
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = ONE;
		#else
			AlphaBlendEnable = (AlphaBlendEnable);
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;
			ZWriteEnable = (DepthWrite);
		#endif

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			VertexShader = compile vs_3_0 VS_BundledMesh();
			PixelShader = compile ps_3_0 PS_BundledMesh();
		#endif
	}
}
