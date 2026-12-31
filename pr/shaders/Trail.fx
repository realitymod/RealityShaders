#line 2 "Trail.fx"

/*
	This shader renders lighting for particles that emit smoke trails and other trail effects. It handles specialized particle rendering with Fresnel effects, transparency, and dynamic lighting for trail systems.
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

// UNIFORM INPUTS

float3 _EyePos : EyePos;
float _FresnelOffset : FresnelOffset = 0;

// constant array
struct TemplateParameters
{
	float4 m_uvRangeLMapIntensiyAndParticleMaxSize;
	float4 m_fadeInOutTileFactorAndUVOffsetVelocity;
	float4 m_color1AndLightFactor;
	float4 m_color2;
	float4 m_colorBlendGraph;
	float4 m_transparencyGraph;
	float4 m_sizeGraph;
};

TemplateParameters Template : TemplateParameters;

struct APP2VS
{
	float3 Pos : POSITION;
	float3 LocalCoords : NORMAL0;
	float3 Tangent : NORMAL1;
	float4 IntensityAgeAnimBlendFactorAndAlpha : TEXCOORD0;
	float4 UVOffsets : TEXCOORD1;
	float2 TexCoords : TEXCOORD2;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 WorldPos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1; // .xy = Diffuse1; .zw = Diffuse2
	float2 HemiTex : TEXCOORD2;
	float3 Color : TEXCOORD3;
	float3 Maps : TEXCOORD4; // [AlphaBlend, AnimBlend, LMOffset]
};

/*
	[Vertex Shaders]
*/

VS2PS VS_Trail(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	// Unpack vertex attributes
	float Intensity = Input.IntensityAgeAnimBlendFactorAndAlpha[0];
	float Age = Input.IntensityAgeAnimBlendFactorAndAlpha[1];
	float AnimBlendFactor = Input.IntensityAgeAnimBlendFactorAndAlpha[2];
	float Alpha = Input.IntensityAgeAnimBlendFactorAndAlpha[3];

	// Compute and age cubic polynomial factors
	float Age2 = Age * Age;
	float Age3 = Age2 * Age;
	float4 CubicPolynomial = float4(Age3, Age2, Age, 1.0);
	float Size = min(dot(Template.m_sizeGraph, CubicPolynomial), 1.0) * Template.m_uvRangeLMapIntensiyAndParticleMaxSize.w;
	float ColorBlendFactor = min(dot(Template.m_colorBlendGraph, CubicPolynomial), 1.0);
	float AlphaBlendFactor = min(dot(Template.m_transparencyGraph, CubicPolynomial), 1.0) * Alpha;

	// Displace vertex
	float3 WorldPos = Input.Pos.xyz;
	float4 ViewPos = mul(float4(WorldPos + Size * (Input.LocalCoords.xyz * Input.TexCoords.y), 1.0), _ViewMat);
	Output.HPos = mul(ViewPos, _ProjMat);
	Output.WorldPos = float4(WorldPos, Output.HPos.w);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.WorldPos.w = Output.HPos.w + 1.0;
	#endif

	// Project eyevec to Tangent vector to get position on axis
	float3 ViewVec = _EyePos.xyz - WorldPos;
	float TanPos = dot(ViewVec, Input.Tangent);
	// Closest point to camera
	float3 AxisVec = ViewVec - (Input.Tangent * TanPos);
	AxisVec = normalize(AxisVec);
	// Find rotation around axis
	float3 Normal = cross(Input.Tangent, -Input.LocalCoords);
	// Fade values
	float FadeIn = saturate(Age / Template.m_fadeInOutTileFactorAndUVOffsetVelocity.x);
	float FadeOut = saturate((1.0 - Age) / Template.m_fadeInOutTileFactorAndUVOffsetVelocity.y);
	float FadeFactor = dot(AxisVec, Normal);
	FadeFactor *= FadeFactor;
	FadeFactor += _FresnelOffset;
	FadeFactor *= FadeIn * FadeOut;

	// Output vertex factors
	Output.Color = lerp(Template.m_color1AndLightFactor.rgb, Template.m_color2.rgb, ColorBlendFactor);
	Output.Maps[0] = AlphaBlendFactor * FadeFactor;
	Output.Maps[1] = AnimBlendFactor;
	Output.Maps[2] = GetAltitude(WorldPos, Template.m_uvRangeLMapIntensiyAndParticleMaxSize.z);

	// Compute texcoords for trail
	float2 RotatedTexCoords = Input.TexCoords;
	RotatedTexCoords.x -= Age * Template.m_fadeInOutTileFactorAndUVOffsetVelocity.w;
	RotatedTexCoords.xy *= Template.m_uvRangeLMapIntensiyAndParticleMaxSize.xy;
	RotatedTexCoords.x *= Template.m_fadeInOutTileFactorAndUVOffsetVelocity.z / Template.m_uvRangeLMapIntensiyAndParticleMaxSize.w;

	// Bias texcoords
	RotatedTexCoords.y = -RotatedTexCoords.y;
	RotatedTexCoords.xy += Template.m_uvRangeLMapIntensiyAndParticleMaxSize.xy;
	RotatedTexCoords.y *= 0.5;

	// Offset texcoords
	float4 UVOffsets = DECODE_SHORT(Input.UVOffsets);
	Output.Tex0 = RotatedTexCoords.xyxy + UVOffsets.xyzw;
	Output.HemiTex = RPixel_GetHemiTex(WorldPos, 0.0, _HemiMapInfo.xyz, true);

	return Output;
}

/*
	[Pixel Shaders]
*/

struct VFactors
{
	float AlphaBlend;
	float AnimationBlend;
	float LightMapOffset;
};

VFactors GetVFactors(VS2PS Input)
{
	VFactors Output = (VFactors)0.0;
	Output.AlphaBlend = Input.Maps[0];
	Output.AnimationBlend = Input.Maps[1];
	Output.LightMapOffset = Input.Maps[2];
	return Output;
}

RGraphics_PS2FB PS_Trail_ShowFill(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;
	Output.Color = _EffectSunColor.rrrr;
	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.WorldPos.w);
	#endif
	return Output;
}

RGraphics_PS2FB PS_Trail_Low(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	// Vertex blend factors
	VFactors VF = GetVFactors(Input);
	float FogDistance = Ra_GetFogDistance(Input.WorldPos, float4(_EyePos, 1.0));

	// Lighting
	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	float4 LightColor = float4(Input.Color.rgb, VF.AlphaBlend);
	float4 OutputColor = DiffuseMap * LightColor;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.WorldPos.w);
	#endif

	return Output;
}

RGraphics_PS2FB PS_Trail_Medium(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	// Vertex blend factors
	VFactors VF = GetVFactors(Input);
	float FogDistance = Ra_GetFogDistance(Input.WorldPos, float4(_EyePos, 1.0));

	// Texture data
	float4 TDiffuse1 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	float4 TDiffuse2 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.zw));
	float4 DiffuseMap = lerp(TDiffuse1, TDiffuse2, VF.AnimationBlend);

	// Lighting
	float3 Lighting = GetParticleLighting(1.0, VF.LightMapOffset, saturate(Template.m_color1AndLightFactor.a));
	float4 LightColor = float4(Input.Color.rgb * Lighting, VF.AlphaBlend);
	float4 OutputColor = DiffuseMap * LightColor;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.WorldPos.w);
	#endif

	return Output;
}

RGraphics_PS2FB PS_Trail_High(VS2PS Input)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	// Vertex blend factors
	VFactors VF = GetVFactors(Input);
	float FogDistance = Ra_GetFogDistance(Input.WorldPos, float4(_EyePos, 1.0));

	// Get diffuse map
	float4 TDiffuse1 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	float4 TDiffuse2 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.zw));
	float4 DiffuseMap = lerp(TDiffuse1, TDiffuse2, VF.AnimationBlend);

	// Get hemi map
	float4 HemiMap = tex2D(SampleLUT, Input.HemiTex);

	// Apply lighting
	float3 Lighting = GetParticleLighting(HemiMap.a, VF.LightMapOffset, saturate(Template.m_color1AndLightFactor.a));
	float4 LightColor = float4(Input.Color.rgb * Lighting, VF.AlphaBlend);
	float4 OutputColor = DiffuseMap * LightColor;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Input.WorldPos.w);
	#endif

	return Output;
}

// Ordinary technique

#define GET_RENDERSTATES_TRAIL(SRCBLEND, DESTBLEND) \
	CullMode = NONE; \
	ZEnable = TRUE; \
	ZFunc = PR_ZFUNC_WITHEQUAL; \
	ZWriteEnable = FALSE; \
	StencilEnable = FALSE; \
	StencilFunc = ALWAYS; \
	StencilPass = ZERO; \
	AlphaBlendEnable = TRUE; \
	SrcBlend = SRCBLEND; \
	DestBlend = DESTBLEND;

/*	int Declaration[] =
	{
		// StreamNo, DataType, Usage, UsageIdx
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_POSITION, 0 },
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_NORMAL, 0 },
		{ 0, D3DDECLTYPE_FLOAT3, D3DDECLUSAGE_NORMAL, 1 },
		{ 0, D3DDECLTYPE_FLOAT4, D3DDECLUSAGE_TEXCOORD, 0 },
		{ 0, D3DDECLTYPE_SHORT4, D3DDECLUSAGE_TEXCOORD, 1 },
		{ 0, D3DDECLTYPE_FLOAT2, D3DDECLUSAGE_TEXCOORD, 2 },
		DECLARATION_END	// End macro
	};
*/

struct VS2PS_Debug
{
	float4 HPos : POSITION;
	#if PR_DEBUG_POSITION
		float4 DebugPos : TEXCOORD0;
	#elif PR_DEBUG_DEPTH
		float DebugDepth : TEXCOORD0;
	#elif PR_DEBUG_NORMALS
		float4 DebugNormal : TEXCOORD0;
	#elif PR_DEBUG_OVERDRAW
		float2 DebugTex0 : TEXCOORD0;
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float Age = Input.IntensityAgeAnimBlendFactorAndAlpha[1];
	float Age2 = Age * Age;
	float Age3 = Age2 * Age;
	float4 CubicPolynomial = float4(Age3, Age2, Age, 1.0);
	float Size = min(dot(Template.m_sizeGraph, CubicPolynomial), 1.0) * Template.m_uvRangeLMapIntensiyAndParticleMaxSize.w;

	float3 WorldPos = Input.Pos.xyz;
	float4 ViewPos = mul(float4(WorldPos + Size * (Input.LocalCoords.xyz * Input.TexCoords.y), 1.0), _ViewMat);
	Output.HPos = mul(ViewPos, _ProjMat);

	#if PR_LOG_DEPTH || PR_DEBUG_DEPTH
		float LogDepth = Output.HPos.w + 1.0;
	#endif

	#if PR_DEBUG_POSITION
		Output.DebugPos.xyz = WorldPos;
		#if PR_LOG_DEPTH
			Output.DebugPos.w = LogDepth;
		#endif
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = LogDepth;
	#elif PR_DEBUG_NORMALS
		Output.DebugNormal.xyz = cross(Input.Tangent, -Input.LocalCoords);
		#if PR_LOG_DEPTH
			Output.DebugNormal.w = LogDepth;
		#endif
	#elif PR_DEBUG_OVERDRAW
		float2 RotatedTexCoords = Input.TexCoords;
		RotatedTexCoords.x -= Age * Template.m_fadeInOutTileFactorAndUVOffsetVelocity.w;
		RotatedTexCoords.xy *= Template.m_uvRangeLMapIntensiyAndParticleMaxSize.xy;
		RotatedTexCoords.x *= Template.m_fadeInOutTileFactorAndUVOffsetVelocity.z / Template.m_uvRangeLMapIntensiyAndParticleMaxSize.w;
		RotatedTexCoords.y = -RotatedTexCoords.y;
		RotatedTexCoords.xy += Template.m_uvRangeLMapIntensiyAndParticleMaxSize.xy;
		RotatedTexCoords.y *= 0.5;

		float4 UVOffsets = DECODE_SHORT(Input.UVOffsets);
		Output.DebugTex0 = RotatedTexCoords.xy + UVOffsets.xy;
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
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(normalize(Input.DebugNormal.xyz)), 1.0);
		#if PR_LOG_DEPTH
			Output.Depth = RDepth_ApplyLogarithmicDepth(Input.DebugNormal.w);
		#endif
	#elif PR_DEBUG_OVERDRAW
		float Alpha = tex2D(SampleDiffuseMap, Input.DebugTex0).a;
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_PARTICLE, Alpha);
	#elif PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_PARTICLE, 1.0);
	#endif

	return Output;
}

technique TrailShowFill
<
>
{
	pass p0
	{
		GET_RENDERSTATES_TRAIL(ONE, ONE)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaRef = (_AlphaPixelTestRef);
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = (_AlphaPixelTestRef);

			VertexShader = compile vs_3_0 VS_Trail();
			PixelShader = compile ps_3_0 PS_Trail_ShowFill();
		#endif
	}
}

technique TrailLow
<
>
{
	pass p0
	{
		GET_RENDERSTATES_TRAIL(SRCALPHA, INVSRCALPHA)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaRef = (_AlphaPixelTestRef);
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = (_AlphaPixelTestRef);

			VertexShader = compile vs_3_0 VS_Trail();
			PixelShader = compile ps_3_0 PS_Trail_Low();
		#endif
	}
}

technique TrailMedium
<
>
{
	pass p0
	{
		GET_RENDERSTATES_TRAIL(SRCALPHA, INVSRCALPHA)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaRef = (_AlphaPixelTestRef);
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = (_AlphaPixelTestRef);

			VertexShader = compile vs_3_0 VS_Trail();
			PixelShader = compile ps_3_0 PS_Trail_Medium();
		#endif
	}
}

technique TrailHigh
<
>
{
	pass p0
	{
		GET_RENDERSTATES_TRAIL(SRCALPHA, INVSRCALPHA)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaRef = (_AlphaPixelTestRef);
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = (_AlphaPixelTestRef);

			VertexShader = compile vs_3_0 VS_Trail();
			PixelShader = compile ps_3_0 PS_Trail_High();
		#endif
	}
}
