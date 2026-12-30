#line 2 "RaShaderSTM.fx"

/*
	This shader renders lighting for static mesh (buildings, static props) and calculates tangent-space lighting. It supports multiple texture layers including base, detail, dirt, and crack maps, with optional parallax mapping and lightmap support. The shader handles complex material properties and surface details for static objects.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "shared/RealityVertex.fxh"
	#include "shared/RealityPixel.fxh"
	#include "RaCommon.fxh"
	#include "RaShaderSTM.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/shared/RealityVertex.fxh"
	#include "shaders/shared/RealityPixel.fxh"
	#include "shaders/RaCommon.fxh"
	#include "shaders/RaShaderSTM.fxh"
#endif

// tl: Alias packed data indices to regular indices:
#if defined(TexBasePackedInd)
	#define BaseTexID TexBasePackedInd
#endif
#if defined(TexDetailPackedInd)
	#define DetailTexID TexDetailPackedInd
#endif
#if defined(TexDirtPackedInd)
	#define DirtTexID TexDirtPackedInd
#endif
#if defined(TexCrackPackedInd)
	#define CrackTexID TexCrackPackedInd
#endif
#if defined(TexLightMapPackedInd)
	#define LightMapTexID TexLightMapPackedInd
#endif

#if (_NBASE_ || _NDETAIL_ || _NCRACK_ || _PARALLAXDETAIL_)
	#define _PERPIXEL_
#else
	// Only use crackmap if we have a per-pixel normalmap
	#define _CRACK_ 0
#endif

#undef _DEBUG_
// #define _DEBUG_
#if defined(_DEBUG_)
	#define _PERPIXEL_
	#define POINTLIGHT
#endif

#define PARALLAX_BIAS 0.0025

// Common vars
Light Lights[NUM_LIGHTS];

struct APP2VS
{
	float4 Pos : POSITION;
	float3 Normal : NORMAL;
	float3 Tan : TANGENT;
	float4 TexSets[NUM_TEXSETS] : TEXCOORD0;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 BaseAndDetail : TEXCOORD1; // .xy = BaseTex; .zw = DetailTex;
	float4 DirtAndCrack : TEXCOORD2; // .xy = DirtTex; .zw = CrackTex;

	float3 WorldTangent : TEXCOORD3;
	float3 WorldBinormal : TEXCOORD4;
	float3 WorldNormal : TEXCOORD5;

	#if _LIGHTMAP_
		float4 LightMapTex : TEXCOORD6;
	#endif
	#if _SHADOW_
		float3 ShadowTex : TEXCOORD7; // .xy = ShadowCoords.xy; .z = ShadowCoords.w;
		float2 LightZW : TEXCOORD8;
	#endif
};

/*
	Common vertex shader methods
*/

float GetBinormalFlipping(APP2VS Input)
{
	return 1.0 + Input.Pos.w * -2.0;
}

VS2PS VS_StaticMesh(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	// Object-space data
	float4 ObjectPos = float4(Input.Pos.xyz, 1.0) * PosUnpack;
	float3 ObjectTangent = Input.Tan * NormalUnpack.x + NormalUnpack.y; // Unpack object-space tangent
	float3 ObjectNormal = Input.Normal * NormalUnpack.x + NormalUnpack.y; // Unpack object-space normal
	float3x3 ObjectTBN = RVertex_GetTangentBasis(ObjectTangent, ObjectNormal, GetBinormalFlipping(Input));

	// Output HPos
	Output.HPos = mul(ObjectPos, WorldViewProjection);
	// Output world-space data
	Output.Pos.xyz = Ra_GetWorldPos(ObjectPos.xyz);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Pos.w = Output.HPos.w + 1.0;
	#endif

	float3x3 WorldTBN = mul(ObjectTBN, (float3x3)World);
	#if defined(_PERPIXEL_)
		Output.WorldTangent = WorldTBN[0];
		Output.WorldBinormal = WorldTBN[1];
	#endif
	Output.WorldNormal = WorldTBN[2];

	#if _BASE_
		Output.BaseAndDetail.xy = Input.TexSets[BaseTexID].xy * TexUnpack;
	#endif
	#if _DETAIL_ || _NDETAIL_
		Output.BaseAndDetail.zw = Input.TexSets[DetailTexID].xy * TexUnpack;
	#endif
	#if _DIRT_
		Output.DirtAndCrack.xy = Input.TexSets[DirtTexID].xy * TexUnpack;
	#endif
	#if _CRACK_
		Output.DirtAndCrack.zw = Input.TexSets[CrackTexID].xy * TexUnpack;
	#endif
	#if _LIGHTMAP_
		Output.LightMapTex.xy = Input.TexSets[LightMapTexID].xy * TexUnpack * LightMapOffset.xy + LightMapOffset.zw;
	#endif
	#if _SHADOW_
		float2 LightZW = 0.0;
		Output.ShadowTex = Ra_GetMeshShadowProjection(ObjectPos, LightZW, false);
		Output.LightZW = LightZW;
	#endif

	return Output;
}

float4 GetDiffuseMap(VS2PS Input, float2 ParallaxTex, out float DiffuseGloss)
{
	float4 Diffuse = 1.0;
	DiffuseGloss = StaticGloss;

	#if _BASE_
		Diffuse = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.BaseAndDetail.xy));
	#endif

	#if _PARALLAXDETAIL_
		float4 Detail = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailMap, ParallaxTex));
	#elif _DETAIL_
		float4 Detail = RDirectXTK_SRGBToLinearEst(tex2D(SampleDetailMap, Input.BaseAndDetail.zw));
	#endif

	#if (_DETAIL_ || _PARALLAXDETAIL_)
		Diffuse.rgb *= Detail.rgb;
		Diffuse.a = Detail.a;
		#if (!_ALPHATEST_)
			DiffuseGloss = Detail.a;
			Diffuse.a = Transparency.a;
		#else
			Diffuse.a *= Transparency.a;
		#endif
	#else
		Diffuse.a *= Transparency.a;
	#endif

	#if _DIRT_
		float4 DirtMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDirtMap, Input.DirtAndCrack.xy));
		Diffuse.rgb *= DirtMap.rgb;
	#endif

	#if _CRACK_
		float4 Crack = RDirectXTK_SRGBToLinearEst(tex2D(SampleCrackMap, Input.DirtAndCrack.zw));
		Diffuse.rgb = lerp(Diffuse.rgb, Crack.rgb, Crack.a);
	#endif

	return Diffuse;
}

// This also includes the composite Gloss map
float3 GetNormalMap(VS2PS Input, float2 ParallaxTex, float3x3 WorldTBN)
{
	float3 TangentNormal = float3(0.0, 0.0, 1.0);
	#if _NBASE_
		TangentNormal = tex2D(SampleNormalMap, Input.BaseAndDetail.xy).xyz;
	#endif
	#if _PARALLAXDETAIL_
		TangentNormal = tex2D(SampleNormalMap, ParallaxTex).xyz;
	#elif _NDETAIL_
		TangentNormal = tex2D(SampleNormalMap, Input.BaseAndDetail.zw).xyz;
	#endif
	#if _NCRACK_
		float3 CrackTangentNormals = tex2D(SampleCrackNormalMap, Input.DirtAndCrack.zw).xyz;
		float CrackMask = tex2D(SampleCrackMap, Input.DirtAndCrack.zw).a;
		TangentNormal = lerp(TangentNormal, CrackTangentNormals, CrackMask);
	#endif

	// [tangent-space] -> [object-space] -> [world-space]
	TangentNormal = normalize(RGraphics_ConvertUNORMtoSNORM_FLT3(TangentNormal));
	float3 WorldNormal = normalize(mul(TangentNormal, WorldTBN));
	return WorldNormal;
}

float4 GetLightmap(VS2PS Input)
{
	#if _LIGHTMAP_
		return RPixel_SampleLightMap(SampleLightMap, Input.LightMapTex.xy, PR_LIGHTMAP_SIZE_OBJECTS);
	#else
		return 1.0;
	#endif
}

float3 GetWorldLightVec(float3 WorldPos)
{
	#if _POINTLIGHT_
		return Ra_GetWorldLightPos(Lights[0].pos.xyz) - WorldPos;
	#else
		return Ra_GetWorldLightDir(-Lights[0].dir.xyz);
	#endif
}

RGraphics_PS2FB PS_StaticMesh(VS2PS Input)
{
	// Initialize variables
	float4 OutputColor = 1.0;
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	// World-space data
	float3 WorldPos = Input.Pos.xyz;
	float3 WorldLightVec = GetWorldLightVec(WorldPos);
	float3 WorldLightDir = normalize(WorldLightVec);
	float3 WorldViewDir = normalize(WorldSpaceCamPos.xyz - WorldPos);
	float3x3 WorldTBN =
	{
		normalize(Input.WorldTangent),
		normalize(Input.WorldBinormal),
		normalize(Input.WorldNormal)
	};
	float FogDistance = Ra_GetFogDistance(Input.Pos, WorldSpaceCamPos);

	// Tangent-space data
	// mul(mat, vec) == mul(vec, transpose(mat))
	float3 TanViewDir = normalize(mul(WorldTBN, WorldViewDir));
	float2 ParallaxTex = RPixel_GetParallaxTex(SampleNormalMap, Input.BaseAndDetail.zw, TanViewDir, ParallaxScaleBias.xy * PARALLAX_BIAS);

	// Prepare texture data
	float Gloss = 0.0;
	float4 ColorMap = GetDiffuseMap(Input, ParallaxTex, Gloss);

	#if defined(_PERPIXEL_)
		float3 WorldNormal = GetNormalMap(Input, ParallaxTex, WorldTBN);
	#else
		float3 WorldNormal = WorldTBN[2];
	#endif

	#if defined(_PERPIXEL_)
		Gloss = Gloss;
	#else
		Gloss = 0.0;
	#endif

	// Prepare lighting data
	RDirectXTK_ColorPair Light = RDirectXTK_ComputeLights(WorldNormal, WorldLightDir, WorldViewDir, SpecularPower);
	float3 DiffuseRGB = (Light.Diffuse * Lights[0].color.rgb);
	float3 SpecularRGB = (Light.Specular * Gloss) * StaticSpecularColor.rgb;

	#if _POINTLIGHT_
		float Attenuation = RPixel_GetLightAttenuation(WorldLightVec, Lights[0].attenuation);
		DiffuseRGB *= Attenuation;
		SpecularRGB *= Attenuation;
		OutputColor.rgb = (ColorMap.rgb * DiffuseRGB) + SpecularRGB;
		OutputColor.rgb *= Ra_GetFogValue(FogDistance);
	#else
		// Directional light + Lightmap etc
		float4 Lightmap = GetLightmap(Input);
		#if _SHADOW_
			float Shadow = RDepth_GetShadowFactor(SampleShadowMap, Input.ShadowTex, Input.LightZW);
			#if _LIGHTMAP_
				Lightmap.g *= Shadow;
			#else
				DiffuseRGB *= Shadow;
				SpecularRGB *= Shadow;
			#endif
		#endif

		// We add ambient to get correct ambient for surfaces parallel to the sun
		// We divide N.L by 5 to prevent complete darkness for surfaces facing away from the sun
		float IDotNL = saturate((1.0 - (Light.DotNL / 5.0)) * 0.65);
		float3 Ambient = StaticSkyColor.rgb * (Lightmap.b * IDotNL);
		float3 BumpedDiffuse = DiffuseRGB + Ambient;
		DiffuseRGB = lerp(Ambient, BumpedDiffuse, Lightmap.g);
		DiffuseRGB += (SinglePointColor.rgb * Lightmap.r);
		DiffuseRGB *= 2.0;

		// Compute Specular
		SpecularRGB *= Lightmap.g;

		OutputColor.rgb = RDirectXTK_CompositeLights(ColorMap.rgb, 0.0, DiffuseRGB, SpecularRGB);
	#endif

	Output.Color = float4(OutputColor.rgb, ColorMap.a);
	#if !_POINTLIGHT_
		Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	#endif
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.Pos.w);
	#endif

	return Output;
};

struct VS2PS_Debug
{
	float4 HPos : POSITION;
	#if PR_DEBUG_POSITION
		float4 DebugPos : TEXCOORD0;
	#elif PR_DEBUG_DEPTH
		float DebugDepth : TEXCOORD0;
	#elif PR_DEBUG_NORMALS
		float4 DebugNormal : TEXCOORD0;
		#if _NBASE_ || _NDETAIL_ || _NCRACK_
			float3 DebugTangent : TEXCOORD1;
			float3 DebugBinormal : TEXCOORD2;
			float4 DebugBaseAndDetail : TEXCOORD3;
			#if _NCRACK_
				float2 DebugCrackTex : TEXCOORD4;
			#endif
		#endif
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float4 ObjectPos = float4(Input.Pos.xyz, 1.0) * PosUnpack;
	Output.HPos = mul(ObjectPos, WorldViewProjection);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = Ra_GetWorldPos(ObjectPos.xyz);
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		float3 ObjectNormal = Input.Normal * NormalUnpack.x + NormalUnpack.y;
		#if _NBASE_ || _NDETAIL_ || _NCRACK_
			float3 ObjectTangent = Input.Tan * NormalUnpack.x + NormalUnpack.y;
			float3x3 ObjectTBN = RVertex_GetTangentBasis(ObjectTangent, ObjectNormal, GetBinormalFlipping(Input));
			float3x3 WorldTBN = mul(ObjectTBN, (float3x3)World);
			Output.DebugTangent = WorldTBN[0];
			Output.DebugBinormal = WorldTBN[1];
			Output.DebugNormal.xyz = WorldTBN[2];
			#if _NBASE_
				Output.DebugBaseAndDetail.xy = Input.TexSets[BaseTexID].xy * TexUnpack;
			#endif
			#if _NDETAIL_
				Output.DebugBaseAndDetail.zw = Input.TexSets[DetailTexID].xy * TexUnpack;
			#endif
			#if _NCRACK_
				Output.DebugCrackTex = Input.TexSets[CrackTexID].xy * TexUnpack;
			#endif
		#else
			Output.DebugNormal.xyz = mul(ObjectNormal, (float3x3)World);
		#endif
		#if PR_LOG_DEPTH
			Output.DebugNormal.w = LogDepth;
		#endif
	#endif

	return Output;
}

RGraphics_PS2FB PS_Debug(VS2PS_Debug Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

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
		#if _NBASE_ || _NDETAIL_ || _NCRACK_
			float3x3 WorldTBN =
			{
				normalize(Input.DebugTangent),
				normalize(Input.DebugBinormal),
				normalize(Input.DebugNormal.xyz)
			};
			float3 TangentNormal = float3(0.0, 0.0, 1.0);
			#if _NBASE_
				TangentNormal = tex2D(SampleNormalMap, Input.DebugBaseAndDetail.xy).xyz;
			#endif
			#if _NDETAIL_
				TangentNormal = tex2D(SampleNormalMap, Input.DebugBaseAndDetail.zw).xyz;
			#endif
			#if _NCRACK_
				float3 CrackTangentNormals = tex2D(SampleCrackNormalMap, Input.DebugCrackTex).xyz;
				float CrackMask = tex2D(SampleCrackMap, Input.DebugCrackTex).a;
				TangentNormal = lerp(TangentNormal, CrackTangentNormals, CrackMask);
			#endif
			TangentNormal = normalize(RGraphics_ConvertUNORMtoSNORM_FLT3(TangentNormal));
			float3 WorldNormal = normalize(mul(TangentNormal, WorldTBN));
		#else
			float3 WorldNormal = normalize(Input.DebugNormal.xyz);
		#endif
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(WorldNormal), 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = RDepth_ApplyLogarithmicDepth(Input.DebugNormal.w);
		#endif
	#elif PR_DEBUG_OVERDRAW || PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_STATICMESH, 1.0);
	#endif

	return Output;
}

technique defaultTechnique
{
	pass p0
	{
		#if defined(ENABLE_WIREFRAME)
			FillMode = WireFrame;
		#endif

		AlphaTestEnable = (AlphaTest);
		AlphaRef = PR_ALPHA_REF; // temporary hack by johan because "m_shaderSettings.m_alphaTestRef = 127" somehow doesn't work

		#if _POINTLIGHT_
			ZFunc = PR_ZFUNC_WITHEQUAL;
			AlphaBlendEnable = TRUE;
			SrcBlend = ONE;
			DestBlend = ONE;
		#endif

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_NOEQUAL;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_NOEQUAL;
			VertexShader = compile vs_3_0 VS_StaticMesh();
			PixelShader = compile ps_3_0 PS_StaticMesh();
		#endif
	}
}
