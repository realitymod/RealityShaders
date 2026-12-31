#line 2 "TerrainShader_Hi.fxh"

/*
	This high-settings terrain shader renders terrain with advanced shading, shadowing, and detail features. It provides high-quality terrain rendering with multiple texture layers, normal mapping, and sophisticated lighting calculations.
*/

#if _HEADERS_
	#include "TerrainShader.fxh"
#else
	#include "shaders/TerrainShader.fxh"
#endif

/*
	Terrainmapping shader
*/

struct VS2PS_FullDetail_Hi
{
	float4 HPos : POSITION;
	float4 Pos : TEXCOORD0;
	float4 Normal : TEXCOORD1; // .xyz = Normal; .w = Depth;
	float4 Tex0 : TEXCOORD2; // .xy = ColorLight; .zw = Detail;
	float4 YPlaneTex : TEXCOORD3; // .xy = Near; .zw = Far;
	float4 XPlaneTex : TEXCOORD4; // .xy = Near; .zw = Far;
	float4 ZPlaneTex : TEXCOORD5; // .xy = Near; .zw = Far;
	float4 LightTex : TEXCOORD6;
};

struct FullDetail
{
	float2 NearYPlane;
	float2 NearXPlane;
	float2 NearZPlane;
	float2 FarYPlane;
	float2 FarXPlane;
	float2 FarZPlane;
};

FullDetail GetFullDetail(float3 MorphedWorldPos, float2 WorldPos)
{
	FullDetail Output = (FullDetail)0.0;

	// Initialize triplanar texcoords
	float3 WorldTex = 0.0;

	// Calculate near texcoords
	WorldTex.x = WorldPos.x * _TexScale.x;
	WorldTex.y = MorphedWorldPos.y * _TexScale.y;
	WorldTex.z = WorldPos.y * _TexScale.z;
	Output.NearYPlane = (WorldTex.xz * _NearTexTiling.z);
	Output.NearXPlane = (WorldTex.zy * _NearTexTiling.xy) + float2(0.0, _NearTexTiling.w);
	Output.NearZPlane = (WorldTex.xy * _NearTexTiling.xy) + float2(0.0, _NearTexTiling.w);
	Output.FarYPlane = (WorldTex.xz * _FarTexTiling.z);
	Output.FarXPlane = (WorldTex.zy * _FarTexTiling.xy) + float2(0.0, _FarTexTiling.w);
	Output.FarZPlane = (WorldTex.xy * _FarTexTiling.xy) + float2(0.0, _FarTexTiling.w);

	return Output;
}

VS2PS_FullDetail_Hi VS_FullDetail_Hi(APP2VS_Shared Input)
{
	VS2PS_FullDetail_Hi Output = (VS2PS_FullDetail_Hi)0.0;
	float4 MorphedWorldPos = GetMorphedWorldPos(Input);
	float2 YPlaneTex = Input.Pos0.xy * _TexScale.xz;

	// tl: output HPos as early as possible.
	Output.HPos = mul(MorphedWorldPos, _ViewProj);
	Output.Pos = MorphedWorldPos;

	// tl: uncompress normal
	Output.Normal.xyz = RGraphics_ConvertUNORMtoSNORM_FLT3(Input.Normal);
	Output.Tex0.xy = ((Input.Pos0.xy * _ScaleBaseUV) * _ColorLightTex.x) + _ColorLightTex.y;
	Output.Tex0.zw = (YPlaneTex * _DetailTex.x) + _DetailTex.y;
	Output.LightTex = ProjToLighting(Output.HPos);

	FullDetail FD = GetFullDetail(MorphedWorldPos.xyz, Input.Pos0.xy);
	Output.YPlaneTex = float4(FD.NearYPlane, FD.FarYPlane);
	Output.XPlaneTex = float4(FD.NearXPlane, FD.FarXPlane);
	Output.ZPlaneTex = float4(FD.NearZPlane, FD.FarZPlane);

	// Output Depth
	#if PR_LOG_DEPTH
		Output.Normal.w = Output.HPos.w + 1.0;
	#endif

	return Output;
}

RGraphics_PS2FB FullDetail_Hi(VS2PS_FullDetail_Hi Input, uniform bool UseMounten, uniform bool UseEnvMap)
{
	RGraphics_PS2FB Output = (RGraphics_PS2FB)0.0;

	float4 WorldPos = Input.Pos;
	float3 WorldNormal = normalize(Input.Normal.xyz);
	float Depth = Input.Normal.w;

	float FogDistance = Ra_GetFogDistance(WorldPos, _CameraPos);
	float LerpValue = GetLerpValue(FogDistance);
	float ScaledLerpValue = LerpValue;
	float TileMorphValue = Ra_GetTileMorphValue(FogDistance);

	float4 AccumLights = tex2Dproj(SampleTex1_Clamp, Input.LightTex);
	float4 Component = tex2D(SampleTex2_Clamp, Input.Tex0.zw);

	float3 BlendValue = GetBlendValue(WorldNormal);
	float3 TerrainLights = Ra_GetUnpackedAccumulatedLight(AccumLights, _SunColor);
	float ComponentSum = dot(Component.xyz, 1.0);
	float ChartContribution = dot(Component.xyz, _ComponentSelector.xyz);

	#if defined(LIGHTONLY)
		float3 OutputColor = TerrainLights;
	#else
		float3 ColorMap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex0_Clamp, Input.Tex0.xy)).rgb;
		float4 LowComponent = tex2D(SampleTex5_Clamp, Input.Tex0.zw);
		float4 YPlaneDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex3_Wrap, Input.YPlaneTex.xy));
		float4 XPlaneDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex6_Wrap, Input.XPlaneTex.xy));
		float4 ZPlaneDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex6_Wrap, Input.ZPlaneTex.xy));
		float3 YPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex4_Wrap, Input.YPlaneTex.zw)).rgb;
		float3 XPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex4_Wrap, Input.XPlaneTex.zw)).rgb;
		float3 ZPlaneLowDetailmap = RDirectXTK_SRGBToLinearEst(tex2D(SampleTex4_Wrap, Input.ZPlaneTex.zw)).rgb;
		float EnvMapScale = YPlaneDetailmap.a;

		// If thermals assume no shadows and gray color
		if (Ra_IsTisActive())
		{
			TerrainLights = Ra_GetUnpackedAccumulatedLight(AccumLights, 0.0);
			TerrainLights += (_SunColor.rgb * 2.0);
			ColorMap.rgb = 1.0 / 3.0;
		}

		float Blue = 0.0;
		Blue += (XPlaneLowDetailmap.g * BlendValue.x);
		Blue += (YPlaneLowDetailmap.r * BlendValue.y);
		Blue += (ZPlaneLowDetailmap.g * BlendValue.z);

		float LowDetailMapBlend = smoothstep(0.0, 1.0, LowComponent.r + LowComponent.g) * ScaledLerpValue;
		float LowDetailMap = lerp(1.0, YPlaneLowDetailmap.b * 2.0, LowDetailMapBlend);
		LowDetailMap *= lerp(1.0, Blue * 2.0, LowComponent.b);

		float4 DetailMap = 0.0;
		if (UseMounten)
		{
			DetailMap += (XPlaneDetailmap * BlendValue.x);
			DetailMap += (YPlaneDetailmap * BlendValue.y);
			DetailMap += (ZPlaneDetailmap * BlendValue.z);
		}
		else
		{
			DetailMap = YPlaneDetailmap;
		}

		float4 BothDetailMap = DetailMap * LowDetailMap;
		float4 OutputDetail = lerp(BothDetailMap * 2.0, LowDetailMap, LerpValue);
		float3 OutputColor = ColorMap.rgb * OutputDetail.rgb;

		if (UseEnvMap)
		{
			float3 Reflection = reflect(normalize(WorldPos.xyz - _CameraPos.xyz), WorldNormal.xyz);
			float3 EnvMapColor = RDirectXTK_SRGBToLinearEst(texCUBE(SamplerTex6_Cube, Reflection)).rgb;
			float InvertedLerpValue = 1.0 - LerpValue;
			OutputColor = lerp(OutputColor, EnvMapColor, EnvMapScale * InvertedLerpValue);
		}

		OutputColor *= TerrainLights;
	#endif

	Output.Color = float4(OutputColor, ChartContribution);
	Ra_ApplyFog(Output.Color.rgb, Ra_GetFogValue(FogDistance));
	RDirectXTK_TonemapAndLinearToSRGBEst(Output.Color);
	Output.Color.rgb *= ChartContribution;

	#if PR_LOG_DEPTH
		Output.Depth = RDepth_ApplyLogarithmicDepth(Depth);
	#endif

	return Output;
}

RGraphics_PS2FB PS_FullDetail_Hi(VS2PS_FullDetail_Hi Input)
{
	return FullDetail_Hi(Input, false, false);
}

RGraphics_PS2FB PS_FullDetail_Hi_Mounten(VS2PS_FullDetail_Hi Input)
{
	return FullDetail_Hi(Input, true, false);
}

RGraphics_PS2FB PS_FullDetail_Hi_EnvMap(VS2PS_FullDetail_Hi Input)
{
	return FullDetail_Hi(Input, false, true);
}

/*
	High terrain technique
*/

technique Hi_Terrain
{
	// Pass 0
	pass ZFillLightMap
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_NOEQUAL;
				ZWriteEnable = TRUE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_NOEQUAL;
			ZWriteEnable = TRUE;
			AlphaBlendEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Shared_ZFillLightMap();
			PixelShader = compile ps_3_0 PS_Shared_ZFillLightMap_1();
		#endif
	}

	// Pass 1
	pass PointLight
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = ONE;
			DestBlend = ONE;

			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			VertexShader = compile vs_3_0 VS_Shared_PointLight_PerVertex();
			PixelShader = compile ps_3_0 PS_Shared_PointLight_PerVertex();
		#endif
	}

	// Pass 2 (removed)
	pass Spotlight { }

	// Pass 3
	pass LowDiffuse
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = FALSE;
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Shared_LowDetail();
			PixelShader = compile ps_3_0 PS_Shared_LowDetail();
		#endif
	}

	// Pass 4
	pass FullDetail
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = ONE;
			DestBlend = ONE;

			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			// ColorWriteEnable = RED|BLUE|GREEN|ALPHA;
			// FillMode = WireFrame;

			VertexShader = compile vs_3_0 VS_FullDetail_Hi();
			PixelShader = compile ps_3_0 PS_FullDetail_Hi();
		#endif
	}

	// Pass 5
	pass FullDetailMounten
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = ONE;
			DestBlend = ONE;

			VertexShader = compile vs_3_0 VS_FullDetail_Hi();
			PixelShader = compile ps_3_0 PS_FullDetail_Hi_Mounten();
		#endif
	}

	// Pass 6 (removed)
	pass Tunnels { }

	// Pass 7
	pass DirectionalLightShadows
	{
		CullMode = CW;

		// ColorWriteEnable = RED|BLUE|GREEN|ALPHA;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = TRUE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = TRUE;
			AlphaBlendEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Shared_DirectionalLightShadows();
			PixelShader = compile ps_3_0 PS_Shared_DirectionalLightShadows();
		#endif
	}

	// Pass 8 (removed)
	pass DirectionalLightShadowsNV { }

	// Pass 9 (obsolete)
	pass DynamicShadowmap { }

	// Pass 10
	pass { }

	// Pass 11
	pass FullDetailWithEnvMap
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				PR_DEBUG_OVERDRAW_RENDERSTATES
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = ONE;
			DestBlend = ONE;

			AlphaTestEnable = TRUE;
			AlphaFunc = GREATER;
			AlphaRef = 0;

			// ColorWriteEnable = RED|BLUE|GREEN|ALPHA;

			VertexShader = compile vs_3_0 VS_FullDetail_Hi();
			PixelShader = compile ps_3_0 PS_FullDetail_Hi_EnvMap();
		#endif
	}

	// Pass 12 (removed)
	pass MulDiffuseFast { }

	// Pass 13
	pass PerPixelPointlight
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = ONE;
			DestBlend = ONE;

			VertexShader = compile vs_3_0 VS_Shared_PointLight_PerPixel();
			PixelShader = compile ps_3_0 PS_Shared_PointLight_PerPixel();
		#endif
	}

	// Pass 14
	pass UnderWater
	{
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_WITHEQUAL;
				ZWriteEnable = FALSE;
				AlphaBlendEnable = TRUE;
				SrcBlend = SRCALPHA;
				DestBlend = INVSRCALPHA;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			AlphaTestEnable = TRUE;
			AlphaRef = 15; // tl: leave cap above 0 for better results
			AlphaFunc = GREATER;
			#if IS_NV4X
				GET_RENDERSTATES_NV4X
			#endif

			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_WITHEQUAL;
			ZWriteEnable = FALSE;
			AlphaBlendEnable = TRUE;
			SrcBlend = SRCALPHA;
			DestBlend = INVSRCALPHA;

			VertexShader = compile vs_3_0 VS_Shared_UnderWater();
			PixelShader = compile ps_3_0 PS_Shared_UnderWater();
		#endif
	}

	// Pass 15
	pass ZFillLightMap2
	{
		// Note: ColorWriteEnable is disabled in code for this
		CullMode = CW;

		#if PR_DEBUG_MODE
			#if PR_DEBUG_OVERDRAW
				ColorWriteEnable = 0;
				AlphaBlendEnable = FALSE;
				ZEnable = FALSE;
				ZWriteEnable = FALSE;
			#else
				#if PR_DEBUG_WIREFRAME
					FillMode = WIREFRAME;
				#endif
				ZEnable = TRUE;
				ZFunc = PR_ZFUNC_NOEQUAL;
				ZWriteEnable = TRUE;
				AlphaBlendEnable = FALSE;
			#endif

			VertexShader = compile vs_3_0 VS_Debug();
			PixelShader = compile ps_3_0 PS_Debug();
		#else
			ZEnable = TRUE;
			ZFunc = PR_ZFUNC_NOEQUAL;
			ZWriteEnable = TRUE;
			AlphaBlendEnable = FALSE;

			VertexShader = compile vs_3_0 VS_Shared_ZFillLightMap();
			PixelShader = compile ps_3_0 PS_Shared_ZFillLightMap_2();
		#endif
	}
}
