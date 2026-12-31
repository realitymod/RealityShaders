#line 2 "Particles.fx"

/*
	Main particle system shader for various effects.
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

// Constant array
struct TemplateParameters
{
	float4 m_uvRangeLMapIntensiyAndParticleMaxSize;
	float4 m_lightColorAndRandomIntensity;
	float4 m_color1AndLightFactor;
	float4 m_color2;
	float4 m_colorBlendGraph;
	float4 m_transparencyGraph;
	float4 m_sizeGraph;
};

// TODO: change the value 10 to the approprite max value for the current hardware, need to make this a variable
TemplateParameters Template[10] : TemplateParameters;

struct APP2VS
{
	float3 Pos : POSITION;
	float2 AgeFactorAndGraphIndex : TEXCOORD0;
	float3 RandomSizeAlphaAndIntensityBlendFactor : TEXCOORD1;
	float2 DisplaceCoords : TEXCOORD2;
	float2 IntensityAndRandomIntensity : TEXCOORD3;
	float2 Rotation : TEXCOORD4;
	float4 UVOffsets : TEXCOORD5;
	float2 TexCoords : TEXCOORD6;
};

struct VS2PS
{
	float4 HPos : POSITION;
	float4 ViewPos : TEXCOORD0;
	float4 Tex0 : TEXCOORD1; // .xy = Diffuse1; .zw = Diffuse2
	float2 HemiTex : TEXCOORD2;
	float3 Color : TEXCOORD3;
	float4 Maps : TEXCOORD4; // [LightMapBlend, Alpha, IntensityBlend, LightMapOffset]
};

/*
	[Vertex Shaders]
*/

VS2PS VS_Particle(APP2VS Input)
{
	VS2PS Output = (VS2PS)0.0;

	// Unpack vertex attributes
	float AgeFactor = Input.AgeFactorAndGraphIndex[0];
	float ID = Input.AgeFactorAndGraphIndex[1];
	float Intensity = Input.IntensityAndRandomIntensity[0];
	float RandomIntensity = Input.IntensityAndRandomIntensity[1];
	float RandomSize = Input.RandomSizeAlphaAndIntensityBlendFactor[0];
	float Alpha = Input.RandomSizeAlphaAndIntensityBlendFactor[1];
	float IntensityBlendFactor = Input.RandomSizeAlphaAndIntensityBlendFactor[2];

	float2 TexCoords = DECODE_SHORT(Input.TexCoords.xy);
	float2 Rotation = DECODE_SHORT(Input.Rotation);
	float4 UVOffsets = DECODE_SHORT(Input.UVOffsets);

	// Compute cubic polynomial factors.
	float AgeFactor2 = AgeFactor * AgeFactor;
	float AgeFactor3 = AgeFactor2 * AgeFactor;
	float4 CubicPolynomial = float4(AgeFactor3, AgeFactor2, AgeFactor, 1.0);
	float ColorBlendFactor = min(dot(Template[ID].m_colorBlendGraph, CubicPolynomial), 1.0);
	float AlphaBlendFactor = min(dot(Template[ID].m_transparencyGraph, CubicPolynomial), 1.0);
	float SizeFactor = min(dot(Template[ID].m_sizeGraph, CubicPolynomial), 1.0);

	float3 Color = lerp(Template[ID].m_color1AndLightFactor.rgb, Template[ID].m_color2.rgb, ColorBlendFactor);
	Output.Color.rgb = (Color * Intensity) + RandomIntensity;

	// Displace vertex
	float3 WorldPos = Input.Pos.xyz;
	float4 ViewPos = mul(float4(WorldPos, 1.0), _ViewMat);
	float Size = (SizeFactor * Template[ID].m_uvRangeLMapIntensiyAndParticleMaxSize.w) + RandomSize;
	ViewPos.xy += (Input.DisplaceCoords.xy * Size);

	Output.HPos = mul(ViewPos, _ProjMat);
	Output.ViewPos = float4(ViewPos.xyz, Output.HPos.w);

	// Output vertex factors
	Output.Maps[0] = Template[ID].m_color1AndLightFactor.a;
	Output.Maps[1] = AlphaBlendFactor * Alpha;
	Output.Maps[2] = IntensityBlendFactor;
	Output.Maps[3] = GetAltitude(WorldPos, Template[ID].m_uvRangeLMapIntensiyAndParticleMaxSize.z);
	Output.Maps = saturate(Output.Maps);

	// Compute texcoords
	// Rotate and scale to correct u,v space and zoom in.
	float2x2 RotationMat = { Rotation.y, Rotation.x, -Rotation.x, Rotation.y };
	float2 RotatedTexCoords = mul(TexCoords.xy, RotationMat);
	RotatedTexCoords *= Template[ID].m_uvRangeLMapIntensiyAndParticleMaxSize.xy * _UVScale;

	// Bias texcoords
	RotatedTexCoords.y = -RotatedTexCoords.y;
	RotatedTexCoords = RotatedTexCoords + Template[ID].m_uvRangeLMapIntensiyAndParticleMaxSize.xy;
	RotatedTexCoords *= 0.5;

	// Offset texcoords
	Output.Tex0 = RotatedTexCoords.xyxy + UVOffsets.xyzw;
	Output.HemiTex = RPixel_GetHemiTex(WorldPos, 0.0, _HemiMapInfo.xyz, true);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.HPos.z = RDepth_ApplyLogarithmicDepth(Output.HPos.w + 1.0) * Output.HPos.w;
	#endif

	return Output;
}

/*
	[Pixel Shaders]
*/

struct VFactors
{
	float LightMapBlend;
	float AlphaBlend;
	float IntensityBlend;
	float LightMapOffset;
};

VFactors GetVFactors(VS2PS Input)
{
	VFactors Output = (VFactors)0.0;
	Output.LightMapBlend = Input.Maps[0];
	Output.AlphaBlend = Input.Maps[1];
	Output.IntensityBlend = Input.Maps[2];
	Output.LightMapOffset = Input.Maps[3];
	return Output;
}

RGraphics_PS2FB_NoDepth PS_Particle_ShowFill(VS2PS Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;
	Output.Color = _EffectSunColor.rrrr;
	return Output;
}

RGraphics_PS2FB_NoDepth PS_Particle_Low(VS2PS Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	// Get vertex attributes
	VFactors VF = GetVFactors(Input);
	float FogDistance = Ra_GetFogDistance(Input.ViewPos, 0.0);

	// Get diffuse map
	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));

	// Apply lighting
	float4 LightColor = float4(Input.Color.rgb * _EffectSunColor.rgb, VF.AlphaBlend);
	float4 OutputColor = DiffuseMap * LightColor;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	return Output;
}

RGraphics_PS2FB_NoDepth PS_Particle_Medium(VS2PS Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	// Get vertex attributes
	VFactors VF = GetVFactors(Input);
	float FogDistance = Ra_GetFogDistance(Input.ViewPos, 0.0);

	// Get diffuse map
	float4 TDiffuse1 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	float4 TDiffuse2 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.zw));
	float4 DiffuseMap = lerp(TDiffuse1, TDiffuse2, VF.IntensityBlend);

	// Apply lighting
	float3 Lighting = GetParticleLighting(1.0, VF.LightMapOffset, VF.LightMapBlend);
	float4 LightColor = float4(Input.Color.rgb * Lighting, VF.AlphaBlend);
	float4 OutputColor = DiffuseMap * LightColor;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	return Output;
}

RGraphics_PS2FB_NoDepth PS_Particle_High(VS2PS Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	// Get vertex attributes
	VFactors VF = GetVFactors(Input);
	float FogDistance = Ra_GetFogDistance(Input.ViewPos, 0.0);

	// Get diffuse map
	float4 TDiffuse1 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	float4 TDiffuse2 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.zw));
	float4 DiffuseMap = lerp(TDiffuse1, TDiffuse2, VF.IntensityBlend);

	// Get hemi map
	float4 HemiMap = tex2D(SampleLUT, Input.HemiTex);

	// Apply lighting
	float3 Lighting = GetParticleLighting(HemiMap.a, VF.LightMapOffset, VF.LightMapBlend);
	float4 LightColor = float4(Input.Color.rgb * Lighting, VF.AlphaBlend);
	float4 OutputColor = DiffuseMap * LightColor;

	Output.Color = OutputColor;
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);

	return Output;
}

RGraphics_PS2FB_NoDepth PS_Particle_Low_Additive(VS2PS Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	// Get vertex attributes
	VFactors VF = GetVFactors(Input);
	float FogDistance = Ra_GetFogDistance(Input.ViewPos, 0.0);

	// Textures
	float4 DiffuseMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));

	// Lighting | Mask with alpha since were doing an add
	float4 OutputColor = DiffuseMap * float4(Input.Color.rgb, VF.AlphaBlend);

	Output.Color = OutputColor;
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	Output.Color.a *= Ra_GetFogValue(FogDistance);

	return Output;
}

RGraphics_PS2FB_NoDepth PS_Particle_High_Additive(VS2PS Input)
{
	RGraphics_PS2FB_NoDepth Output = (RGraphics_PS2FB_NoDepth)0.0;

	// Get vertex attributes
	VFactors VF = GetVFactors(Input);
	float FogDistance = Ra_GetFogDistance(Input.ViewPos, 0.0);

	// Textures
	float4 TDiffuse1 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.xy));
	float4 TDiffuse2 = RDirectXTK_SRGBToLinearEst(tex2D(SampleDiffuseMap, Input.Tex0.zw));
	float4 DiffuseMap = lerp(TDiffuse1, TDiffuse2, VF.IntensityBlend);

	// Lighting | Mask with alpha since were doing an add
	float4 OutputColor = DiffuseMap * float4(Input.Color.rgb, VF.AlphaBlend);

	Output.Color = OutputColor;
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	Output.Color.a *= Ra_GetFogValue(FogDistance);

	return Output;
}

#define GET_RENDERSTATES_PARTICLES(SRCBLEND, DESTBLEND) \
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

struct VS2PS_Debug
{
	float4 HPos : POSITION;
	#if PR_DEBUG_POSITION
		float3 DebugPos : TEXCOORD0;
	#elif PR_DEBUG_DEPTH
		float DebugDepth : TEXCOORD0;
	#elif PR_DEBUG_OVERDRAW
		float2 DebugTex0 : TEXCOORD0;
	#endif
};

VS2PS_Debug VS_Debug(APP2VS Input)
{
	VS2PS_Debug Output = (VS2PS_Debug)0.0;

	float AgeFactor = Input.AgeFactorAndGraphIndex[0];
	float ID = Input.AgeFactorAndGraphIndex[1];
	float RandomSize = Input.RandomSizeAlphaAndIntensityBlendFactor[0];

	float AgeFactor2 = AgeFactor * AgeFactor;
	float AgeFactor3 = AgeFactor2 * AgeFactor;
	float4 CubicPolynomial = float4(AgeFactor3, AgeFactor2, AgeFactor, 1.0);
	float SizeFactor = min(dot(Template[ID].m_sizeGraph, CubicPolynomial), 1.0);

	float3 WorldPos = Input.Pos.xyz;
	float4 ViewPos = mul(float4(WorldPos, 1.0), _ViewMat);
	float Size = (SizeFactor * Template[ID].m_uvRangeLMapIntensiyAndParticleMaxSize.w) + RandomSize;
	ViewPos.xy += (Input.DisplaceCoords.xy * Size);
	Output.HPos = mul(ViewPos, _ProjMat);

	#if PR_DEBUG_POSITION
		Output.DebugPos = WorldPos;
	#elif PR_DEBUG_DEPTH
		Output.DebugDepth = Output.HPos.w + 1.0;
	#elif PR_DEBUG_OVERDRAW
		float4 Rotation = DECODE_SHORT(Input.RotationAndWaterSurfaceOffset);
		float2 TexCoords = DECODE_SHORT(Input.TexCoords);
		float4 UVOffsets = DECODE_SHORT(Input.UVOffsets);
		float2x2 RotationMat = { Rotation.y, Rotation.x, -Rotation.x, Rotation.y };
		float2 RotatedTexCoords = mul(TexCoords.xy, RotationMat);

		RotatedTexCoords *= Template[ID].m_uvRangeLMapIntensiyAndParticleMaxSize.xy * _UVScale;
		RotatedTexCoords.y = -RotatedTexCoords.y;
		RotatedTexCoords = RotatedTexCoords + Template[ID].m_uvRangeLMapIntensiyAndParticleMaxSize.xy;
		RotatedTexCoords *= 0.5;
		Output.DebugTex0 = RotatedTexCoords + UVOffsets.xy;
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
		Output.Color = float4(RGraphics_ConvertSNORMtoUNORM_FLT3(float3(0.0, 0.0, 1.0)), 1.0);
	#elif PR_DEBUG_OVERDRAW
		float Alpha = tex2D(SampleDiffuseMap, Input.DebugTex0).a;
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_PARTICLE, Alpha);
	#elif PR_DEBUG_WIREFRAME
		Output.Color = float4(PR_DEBUG_OVERDRAW_COLOR_PARTICLE, 1.0);
	#endif

	return Output;
}

technique ParticleShowFill
{
	pass p0
	{
		GET_RENDERSTATES_PARTICLES(ONE, ONE)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaFunc = GREATER;
				AlphaRef = 0;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Particle();
			PixelShader = compile ps_3_0 PS_Particle_ShowFill();
		#endif
	}
}

technique ParticleLow
{
	pass p0
	{
		GET_RENDERSTATES_PARTICLES(SRCALPHA, INVSRCALPHA)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaFunc = GREATER;
				AlphaRef = 0;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Particle();
			PixelShader = compile ps_3_0 PS_Particle_Low();
		#endif
	}
}

technique ParticleMedium
{
	pass p0
	{
		GET_RENDERSTATES_PARTICLES(SRCALPHA, INVSRCALPHA)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaFunc = GREATER;
				AlphaRef = 0;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Particle();
			PixelShader = compile ps_3_0 PS_Particle_Medium();
		#endif
	}
}

technique ParticleHigh
{
	pass p0
	{
		GET_RENDERSTATES_PARTICLES(SRCALPHA, INVSRCALPHA)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaFunc = GREATER;
				AlphaRef = 0;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Particle();
			PixelShader = compile ps_3_0 PS_Particle_High();
		#endif
	}
}

technique AdditiveLow
{
	pass p0
	{
		GET_RENDERSTATES_PARTICLES(SRCALPHA, ONE)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaFunc = GREATER;
				AlphaRef = 0;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Particle();
			PixelShader = compile ps_3_0 PS_Particle_Low_Additive();
		#endif
	}
}

technique AdditiveHigh
{
	pass p0
	{
		GET_RENDERSTATES_PARTICLES(SRCALPHA, ONE)
		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
				ZWriteEnable = FALSE;
				AlphaTestEnable = TRUE;
				AlphaFunc = GREATER;
				AlphaRef = 0;
			#elif PR_DEBUG_WIREFRAME
				FillMode = WIREFRAME;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Particle();
			PixelShader = compile ps_3_0 PS_Particle_High_Additive();
		#endif
	}
}
