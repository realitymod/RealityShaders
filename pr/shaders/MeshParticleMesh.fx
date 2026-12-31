#line 2 "MeshParticleMesh.fx"

/*
	Handles mesh-based particle system rendering.
*/

#if _HEADERS_
	#include "RealityGraphics.fxh"
	#include "shared/RealityDepth.fxh"
	#include "shared/RealityDirectXTK.fxh"
	#include "shared/RealityPixel.fxh"
	#include "RaCommon.fxh"
	#include "FXCommon.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
	#include "shaders/shared/RealityDepth.fxh"
	#include "shaders/shared/RealityDirectXTK.fxh"
	#include "shaders/shared/RealityPixel.fxh"
	#include "shaders/RaCommon.fxh"
	#include "shaders/FXCommon.fxh"
#endif

/*
	[Attributes from app]
*/

float4x4 _WorldViewProj : WorldViewProjection;
float4 _GlobalScale : GlobalScale;

// Once per system instance
// TemplateParameters
float4 m_color1AndLightFactor : COLOR1;
float4 m_color2 : COLOR2;
float4 m_colorBlendGraph : COLORBLENDGRAPH;
float4 m_transparencyGraph : TRANSPARENCYGRAPH;

float4 _AgeAndAlphaArray[26] : AgeAndAlphaArray;
float _LightmapIntensityOffset : LightmapIntensityOffset;
float4x3 _MatOneBoneSkinning[26]: matONEBONESKINNING; /* : register(c50) < bool sparseArray = true; int arrayStart = 50; >; */

struct APP2VS
{
	float4 Pos : POSITION;
	float3 Normal : NORMAL;
	float4 BlendIndices : BLENDINDICES;
	float2 TexCoord : TEXCOORD0;
	float3 Tan : TANGENT;
	float3 Binorm : BINORMAL;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 ViewPos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1; // .xy = DiffuseTex; .zw = HemiTex;
	float4 Color : TEXCOORD2;
	float Altitude : TEXCOORD3;
};

VS2PS VS_Diffuse(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	// Get blend indecies.
	int4 IndexVector = D3DCOLORtoUBYTE4(Input.BlendIndices);

	float3 WorldPos = mul(Input.Pos * _GlobalScale, _MatOneBoneSkinning[IndexVector[0]]);
	Output.HPos = mul(float4(WorldPos.xyz, 1.0), _WorldViewProj);
	Output.ViewPos = Output.HPos;

	// Compute Cubic polynomial factors.
	float Age = _AgeAndAlphaArray[IndexVector[0]][0];
	float Age2 = Age * Age;
	float Age3 = Age2 * Age;
	float4 CubicPolynomial = float4(Age3, Age2, Age, 1.0);
	float ColorBlendFactor = min(dot(m_colorBlendGraph, CubicPolynomial), 1.0);
	Output.Color.rgb = lerp(m_color1AndLightFactor.rgb, m_color2.rgb, ColorBlendFactor);
	Output.Color.a = _AgeAndAlphaArray[IndexVector[0]][1];
	Output.Color = saturate(Output.Color);

	// Get particle lighting
	Output.Altitude = GetAltitude(WorldPos, _LightmapIntensityOffset);

	// Pass-through texcoords
	Output.Tex0.xy = Input.TexCoord;
	Output.Tex0.zw = RPixel_GetHemiTex(WorldPos, 0.0, _HemiMapInfo.xyz, false);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.HPos.z = RDepth_ApplyLogarithmicDepth(Output.HPos.w + 1.0) * Output.HPos.w;
	#endif

	return Output;
}

// Renders 3D debris found in explosions like in PRBot4/Num6
RGraphics_PS2FB_NoDepth PS_Diffuse(VS2PS Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;
	float FogDistance = Ra_GetFogDistance(Input.ViewPos, 0.0);

	// Textures
	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	float4 HemiMap = tex2D(SampleLUT, Input.Tex0.zw);

	// Lighting
	float3 Lighting = GetParticleLighting(HemiMap.a, Input.Altitude, saturate(m_color1AndLightFactor.a));
	float4 LightColor = (Input.Color.rgb * Lighting, Input.Color.a);
	float4 OutputColor = DiffuseMap * LightColor;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	return Output;
}

// Renders circular shockwave found in explosions like in PRBot4/Num6
RGraphics_PS2FB_NoDepth PS_Additive(VS2PS Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	// Textures
	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy)) * Input.Color;
	DiffuseMap.rgb = (_EffectSunColor.b < -0.1) ? float3(1.0, 0.0, 0.0) : DiffuseMap.rgb;

	// Mask with alpha since were doing an add
	float3 AlphaMask = DiffuseMap.aaa * Input.Color.aaa;
	float4 OutputColor = DiffuseMap;

	Output.Color = OutputColor * float4(AlphaMask, 1.0);
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	return Output;
}

#define GET_RENDERSTATES_MESH_PARTICLES(ZWRITE, SRCBLEND, DESTBLEND) \
	ColorWriteEnable = RED|GREEN|BLUE; \
	CullMode = NONE; \
	ZEnable = TRUE; \
	ZFunc = PR_ZFUNC_WITHEQUAL; \
	ZWriteEnable = ZWRITE; \
	AlphaBlendEnable = TRUE; \
	SrcBlend = SRCBLEND; \
	DestBlend = DESTBLEND;

struct VS2PS_Debug
{
	float4 HPos : POSITION;
	#if PR_DEBUG_POSITION
		float3 DebugPos : TEXCOORD0;
	#elif PR_DEBUG_DEPTH
		float DebugDepth : TEXCOORD0;
	#elif PR_DEBUG_NORMALS
		float3 DebugNormal : TEXCOORD0;
	#elif PR_DEBUG_OVERDRAW
		float2 DebugTex0 : TEXCOORD0;
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	int4 IndexVector = D3DCOLORtoUBYTE4(Input.BlendIndices);
	float3 WorldPos = mul(Input.Pos * _GlobalScale, _MatOneBoneSkinning[IndexVector[0]]);
	Output.HPos = mul(float4(WorldPos.xyz, 1.0), _WorldViewProj);

	#if PR_DEBUG_POSITION
		Output.DebugPos = WorldPos;
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = Output.HPos.w + 1.0;
	#elif PR_DEBUG_NORMALS
		Output.DebugNormal = mul(Input.Normal, (float3x3)_MatOneBoneSkinning[IndexVector[0]]);
	#elif PR_DEBUG_OVERDRAW
		Output.DebugTex0 = Input.TexCoord;
	#endif

	#if PR_LOG_DEPTH
		Output.HPos.z = RDepth_ApplyLogarithmicDepth(Output.HPos.w + 1.0) * Output.HPos.w;
	#endif

	return Output;
}

RGraphics_PS2FB_NoDepth PS_Debug(VS2PS_Debug Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	#if PR_DEBUG_POSITION
		Output.Color = float4(Input.DebugPos, 1.0);
	#elif PR_DEBUG_DEPTH
		float DepthColor = RDepth_ApplyLogarithmicDepth(Input.DebugDepth);
		Output.Color = float4(DepthColor.xxx, 1.0);
	#elif PR_DEBUG_NORMALS
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(normalize(Input.DebugNormal)), 1.0);
	#elif PR_DEBUG_OVERDRAW
		float Alpha = tex2D(SampleDiffuseMap, Input.DebugTex0).a;
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_PARTICLE, Alpha);
	#elif PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_PARTICLE, 1.0);
	#endif

	return Output;
}

technique Diffuse
{
	pass p0
	{
		GET_RENDERSTATES_MESH_PARTICLES(FALSE, SRCALPHA, INVSRCALPHA)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaRef = 0;
				AlphaFunc = GREATER;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = 0;
			AlphaFunc = GREATER;

			VertexShader = compile vs_3_0 VS_Diffuse();
			PixelShader = compile ps_3_0 PS_Diffuse();
		#endif
	}
}

technique Additive
{
	pass p0
	{
		GET_RENDERSTATES_MESH_PARTICLES(FALSE, ONE, ONE)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaRef = 0;
				AlphaFunc = GREATER;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = 0;
			AlphaFunc = GREATER;

			VertexShader = compile vs_3_0 VS_Diffuse();
			PixelShader = compile ps_3_0 PS_Additive();
		#endif
	}
}

technique DiffuseWithZWrite
{
	pass p0
	{
		GET_RENDERSTATES_MESH_PARTICLES(TRUE, SRCALPHA, INVSRCALPHA)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaRef = 0;
				AlphaFunc = GREATER;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = 0;
			AlphaFunc = GREATER;

			VertexShader = compile vs_3_0 VS_Diffuse();
			PixelShader = compile ps_3_0 PS_Diffuse();
		#endif
	}
}
