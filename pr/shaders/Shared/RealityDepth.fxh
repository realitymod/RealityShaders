#line 2 "RealityDepth.fxh"

/*
	This file contains depth-based functions used in various shaders for depth calculations and comparisons.
*/

#include "shaders/RealityGraphics.fxh"
#if !defined(_HEADERS_)
	#include "../RealityGraphics.fxh"
#endif

#if !defined(_HEADERS_)
	#define _HEADERS_
#endif

#if !defined(REALITY_DEPTH)
	#define REALITY_DEPTH

	static float FarPlane = 10000.0;
	static float FCoef = 1.0 / log2(FarPlane + 1.0);

	/*
		Computes receiver-plane depth bias (dz/du, dz/dv) in shadow-map texel space
		via screen-space chain rule, independent of camera distance.
	*/
	float2 RDepth_GetReceiverPlaneBias(float3 ProjCoords)
	{
		float3 DuDx = ddx(ProjCoords);
		float3 DuDy = ddy(ProjCoords);
		float Det = (DuDx.x * DuDy.y) - (DuDx.y * DuDy.x);

		// Guard against degenerate triangles without dynamic branching
		float SafeDet = (abs(Det) > 1e-10) ? Det : 1.0;
		float2 PlaneBias = 0.0;
		PlaneBias.x = ((DuDy.y * DuDx.z) - (DuDx.y * DuDy.z)) / SafeDet;
		PlaneBias.y = ((DuDx.x * DuDy.z) - (DuDy.x * DuDx.z)) / SafeDet;
		PlaneBias = (abs(Det) > 1e-10) ? PlaneBias : 0.0;

		return clamp(PlaneBias * PR_SHADOWMAP_TEXEL, -0.005, 0.005);
	}

	/*
		Gets slope-scaled shadow bias from depth
		---
		Source: https://download.nvidia.com/developer/presentations/2004/GPU_Jackpot/Shadow_Mapping.pdf
	*/
	float RDepth_GetSlopedBasedBias(float ProjectedDepth, uniform float SlopeScale = PR_SLOPESCALE_OBJECT, uniform float Bias = PR_DEPTHBIAS_OBJECT)
	{
		float M = min(max(abs(ddx(ProjectedDepth)), abs(ddy(ProjectedDepth))), 0.01);
		return Bias + (M * SlopeScale);
	}

	/*
		Converts linear depth to logarithmic depth in the pixel shader
		---
		Source: https://outerra.blogspot.com/2013/07/logarithmic-depth-buffer-optimizations.html
	*/
	float RDepth_ApplyLogarithmicDepth(float Depth)
	{
		return saturate(log2(Depth) * FCoef);
	}

	/*
		Transforms the vertex position's depth from World/Object space to light space
		---
		NOTE: Make sure Pos and matrices are in same space!
	*/
	float4 RDepth_GetMeshShadowProjection(float4 Pos, float4x4 LightTrapezMat, float4x4 LightMat, out float2 Depth)
	{
		float4 LightCoords = mul(Pos, LightMat);
		float4 ShadowCoords = mul(Pos, LightTrapezMat);

		// Output depth for map rendering
		Depth = LightCoords.zw;

		// (Lz * Sw) / Lw -> Lz / Lw
		ShadowCoords.z = (LightCoords.z * ShadowCoords.w) / LightCoords.w;

		return ShadowCoords;
	}

	/*
		Compares the depth between the shadowmap's depth (ShadowSampler) and the vertex position's transformed, light-space depth (ShadowCoords.z)
	*/
	float RDepth_GetShadowFactor(sampler ShadowSampler, float4 ShadowCoords)
	{
		float InvW = 1.0 / max(abs(ShadowCoords.w), 1e-6);
		float3 ProjCoords = ShadowCoords.xyz * InvW;
		float2 TexelDepthSlope = RDepth_GetReceiverPlaneBias(ProjCoords);

		// Quantization + small planar safety margin
		float BaseBias = PR_DEPTHBIAS_OBJECT + (dot(abs(TexelDepthSlope), 0.5) * PR_SLOPESCALE_OBJECT);

		#if PR_IS_REVERSED_Z
			float CompareDepth = ProjCoords.z + BaseBias;
		#else
			float CompareDepth = ProjCoords.z - BaseBias;
		#endif

		float Shadow = 1.0;

		#if NVIDIA
			// Hardware 2x2 PCF per tap via tex2Dproj (16 effective samples total)
			float2 OffsetA = float2( 0.5, 0.5) * PR_SHADOWMAP_TEXEL;
			float2 OffsetB = float2(-0.5, 0.5) * PR_SHADOWMAP_TEXEL;

			float4 TapDepths = saturate(CompareDepth + float4(
				dot(float2( 0.5,  0.5), TexelDepthSlope),
				dot(float2(-0.5, -0.5), TexelDepthSlope),
				dot(float2(-0.5,  0.5), TexelDepthSlope),
				dot(float2( 0.5, -0.5), TexelDepthSlope)
			));

			float4 Samples = 0.0;
			Samples.x = tex2Dproj(ShadowSampler, float4(ProjCoords.xy + OffsetA, TapDepths.x, 1.0)).r;
			Samples.y = tex2Dproj(ShadowSampler, float4(ProjCoords.xy - OffsetA, TapDepths.y, 1.0)).r;
			Samples.z = tex2Dproj(ShadowSampler, float4(ProjCoords.xy + OffsetB, TapDepths.z, 1.0)).r;
			Samples.w = tex2Dproj(ShadowSampler, float4(ProjCoords.xy - OffsetB, TapDepths.w, 1.0)).r;

			#if PR_IS_REVERSED_Z
				Shadow = 1.0 - dot(Samples, 0.25);
			#else
				Shadow = dot(Samples, 0.25);
			#endif
		#else
			// 4-tap bilinear PCF with depth reads & per-tap plane bias
			float2 TexelPos = ProjCoords.xy * PR_SHADOWMAP_SIZE - 0.5;
			float2 FracPos = frac(TexelPos);
			float2 IFracPos = 1.0 - FracPos;
			float2 BaseUV = (floor(TexelPos) + 0.5) * PR_SHADOWMAP_TEXEL;

			float4 Samples = 0.0;
			Samples.x = tex2D(ShadowSampler, BaseUV).r;
			Samples.y = tex2D(ShadowSampler, BaseUV + float2(PR_SHADOWMAP_TEXEL, 0.0)).r;
			Samples.z = tex2D(ShadowSampler, BaseUV + float2(0.0, PR_SHADOWMAP_TEXEL)).r;
			Samples.w = tex2D(ShadowSampler, BaseUV + float2(PR_SHADOWMAP_TEXEL, PR_SHADOWMAP_TEXEL)).r;

			float4 TapDepths = saturate(CompareDepth + float4(
				dot(float2(-FracPos.x, -FracPos.y), TexelDepthSlope),
				dot(float2(IFracPos.x, -FracPos.y), TexelDepthSlope),
				dot(float2(-FracPos.x, IFracPos.y), TexelDepthSlope),
				dot(float2(IFracPos.x, IFracPos.y), TexelDepthSlope)
			));

			#if PR_IS_REVERSED_Z
				float4 CMPBits = float4(TapDepths >= Samples);
			#else
				float4 CMPBits = float4(TapDepths <= Samples);
			#endif

			float Top = lerp(CMPBits.x, CMPBits.y, FracPos.x);
			float Bottom = lerp(CMPBits.z, CMPBits.w, FracPos.x);
			Shadow = lerp(Top, Bottom, FracPos.y);
		#endif

		// Return lit (1.0) outside shadow frustum or behind light near plane
		bool OutOfBounds =
			(ShadowCoords.w <= 0.0)
			|| any(ProjCoords.xy < 0.0)
			|| any(ProjCoords.xy > 1.0)
			|| (ProjCoords.z >= 1.0)
			|| (ProjCoords.z <= 0.0);
		return (OutOfBounds) ? 1.0 : Shadow;
	}

	void RDepth_ReverseDepth(inout float4 HPos)
	{
		// HPos.z = (1.0 - (HPos.z / HPos.w)) * HPos.w;
	}

#endif
