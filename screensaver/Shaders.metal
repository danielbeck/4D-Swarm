#include <metal_stdlib>
using namespace metal;

struct SwarmVertex {
    float2 position;
    float4 color;
};

struct FragmentInput {
    float4 position [[position]];
    float4 color;
};

vertex FragmentInput swarmVertex(uint vertexID [[vertex_id]],
                                 device const SwarmVertex *vertices [[buffer(0)]]) {
    FragmentInput output;
    output.position = float4(vertices[vertexID].position, 0.0, 1.0);
    output.color = vertices[vertexID].color;
    return output;
}

fragment float4 swarmFragment(FragmentInput input [[stage_in]]) {
    return input.color;
}
