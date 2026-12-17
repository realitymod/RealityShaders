#line 2 "RealityDepth.fxh"

/*
	This file contains depth-based functions used in various shaders for depth calculations and comparisons.
*/

#if _HEADERS_
	#include "../RealityGraphics.fxh"
#else
	#include "shaders/RealityGraphics.fxh"
#endif

#if _HEADERS_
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
		Transforms the vertex position from World/Object space to trapezoidal shadow space and outputs LightZW for pixel-shader division
		---
		NOTE: Make sure Pos and matrices are in same space!
	*/
	float4 RDepth_GetMeshShadowProjection(float4 Pos, float4x4 LightTrapezMat, float4x4 LightMat, out float2 LightZW)
	{
		float4 LightCoords = mul(Pos, LightMat);
		float4 ShadowCoords = mul(Pos, LightTrapezMat);

		// Output light-space Z and W for pixel-shader division (LightZ / LightW)
		LightZW = LightCoords.zw;

		// For hardware depth buffer writes (NVIDIA ColorWriteEnable = 0), HPos.z / HPos.w == LightZ / LightW
		ShadowCoords.z = (LightCoords.z * ShadowCoords.w) / LightCoords.w;

		return ShadowCoords;
	}

	/*
		Compares the depth between the shadowmap's depth (ShadowSampler) and the light-space depth (LightZW.x / LightZW.y) in the pixel shader
	*/
	float RDepth_GetShadowFactor(sampler ShadowSampler, float3 ShadowTex, float2 LightZW)
	{
		float3 ProjCoords;
		ProjCoords.xy = ShadowTex.xy / ShadowTex.z;
		ProjCoords.z = LightZW.x / LightZW.y;
		float2 TexelDepthSlope = RDepth_GetReceiverPlaneBias(ProjCoords);

		// Quantization + small planar safety margin
		float BaseBias = PR_DEPTHBIAS_OBJECT + (dot(abs(TexelDepthSlope), 0.5) * PR_SLOPESCALE_OBJECT);

		#if PR_IS_REVERSED_Z
			float CompareDepth = ProjCoords.z + BaseBias;
		#else
			float CompareDepth = ProjCoords.z - BaseBias;
		#endif

		float Shadow = 1.0;

		// 4-tap bilinear PCF with per-tap plane bias
		float2 TexelPos = ProjCoords.xy * PR_SHADOWMAP_SIZE - 0.5;
		float2 FracPos = frac(TexelPos);
		float2 IFracPos = 1.0 - FracPos;
		float2 BaseUV = (floor(TexelPos) + 0.5) * PR_SHADOWMAP_TEXEL;

		float4 TapDepths = CompareDepth + float4(
			dot(float2(-FracPos.x, -FracPos.y), TexelDepthSlope),
			dot(float2(IFracPos.x, -FracPos.y), TexelDepthSlope),
			dot(float2(-FracPos.x, IFracPos.y), TexelDepthSlope),
			dot(float2(IFracPos.x, IFracPos.y), TexelDepthSlope)
		);
		#if PR_IS_REVERSED_Z
			TapDepths = clamp(TapDepths, 0.0, 1.0 - PR_DEPTHBIAS_CLAMP);
		#else
			TapDepths = clamp(TapDepths, PR_DEPTHBIAS_CLAMP, 1.0);
		#endif

		/*
			NVIDIA: ShadowSampler is a hardware shadow map, so the sampler compares texcoord.z against the stored depth and returns the result (0.0 or 1.0).

			Others: ShadowSampler is a color texture, so the sampler ignores texcoord.z and returns the stored depth.

			The CMPBits test below is correct for both, but only if each tap sends its depth in texcoord.z.
		*/
		float4 Samples = 0.0;
		Samples.x = tex2Dproj(ShadowSampler, float4(BaseUV, TapDepths.x, 1.0)).r;
		Samples.y = tex2Dproj(ShadowSampler, float4(BaseUV + float2(PR_SHADOWMAP_TEXEL, 0.0), TapDepths.y, 1.0)).r;
		Samples.z = tex2Dproj(ShadowSampler, float4(BaseUV + float2(0.0, PR_SHADOWMAP_TEXEL), TapDepths.z, 1.0)).r;
		Samples.w = tex2Dproj(ShadowSampler, float4(BaseUV + float2(PR_SHADOWMAP_TEXEL, PR_SHADOWMAP_TEXEL), TapDepths.w, 1.0)).r;

		#if PR_IS_REVERSED_Z
			float4 CMPBits = float4(TapDepths >= Samples);
		#else
			float4 CMPBits = float4(TapDepths <= Samples);
		#endif

		float Top = lerp(CMPBits.x, CMPBits.y, FracPos.x);
		float Bottom = lerp(CMPBits.z, CMPBits.w, FracPos.x);
		Shadow = lerp(Top, Bottom, FracPos.y);

		// Return lit (1.0) outside shadow frustum or behind light near plane
		bool OutOfBounds =
			(ShadowTex.z <= 0.0)
			|| (LightZW.y <= 0.0)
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
