#include <metal_stdlib>
using namespace metal;

struct MeshVertex {
    float3 position;
    float3 normal;
};

struct InstanceData {
    float4 position;
    float4 velocity;
    float4 color;
    float scale;
    float shape;
    float2 padding;
};

struct Uniforms {
    float4 cameraPosition;
    float4 cameraDirection;
    float4 cameraRight;
    float4 cameraUp;
    float aspect;
    float projectionScale;
    float nearPlane;
    float farPlane;
};

struct FragmentInput {
    float4 position [[position]];
    float pointSize [[point_size]];
    float3 normal;
    float3 worldPosition;
    float4 color;
    float depth;
    float axialAlpha;
};

vertex FragmentInput swarmVertex(uint vertexID [[vertex_id]],
                                 uint instanceID [[instance_id]],
                                 device const MeshVertex *vertices [[buffer(0)]],
                                 device const InstanceData *instances [[buffer(1)]],
                                 constant Uniforms &uniforms [[buffer(2)]]) {
    MeshVertex mesh = vertices[vertexID];
    InstanceData instance = instances[instanceID];
    float3 local = mesh.position * instance.scale;
    float3 normal = mesh.normal;
    float3 direction = length(instance.velocity.xyz) > 0.0001
        ? normalize(instance.velocity.xyz) : float3(0, 1, 0);
    float3 helper = abs(direction.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0);
    float3 tangent = normalize(cross(helper, direction));
    float3 bitangent = cross(direction, tangent);
    float3 world = instance.position.xyz
        + tangent * local.x + direction * local.y + bitangent * local.z;
    float3 worldNormal = normalize(
        tangent * normal.x + direction * normal.y + bitangent * normal.z);
    float3 relative = world - uniforms.cameraPosition.xyz;
    float depth = max(uniforms.nearPlane,
        dot(relative, -uniforms.cameraDirection.xyz));
    float x = dot(relative, uniforms.cameraRight.xyz)
        * uniforms.projectionScale / (uniforms.aspect * depth);
    float y = dot(relative, uniforms.cameraUp.xyz)
        * uniforms.projectionScale / depth;
    float a = uniforms.farPlane / (uniforms.farPlane - uniforms.nearPlane);
    float b = -uniforms.farPlane * uniforms.nearPlane
        / (uniforms.farPlane - uniforms.nearPlane);

    FragmentInput output;
    output.position = float4(x * depth, y * depth, a * depth + b, depth);
    output.pointSize = 1;
    output.normal = worldNormal;
    output.worldPosition = world;
    output.color = instance.color;
    output.depth = depth;
    output.axialAlpha = instance.shape > 0.5 ? 1.0
        : 1.0 - clamp(0.5 - mesh.position.y / 1.15, 0.0, 1.0);
    return output;
}

fragment float4 swarmFragment(FragmentInput input [[stage_in]]) {
    float3 normal = normalize(input.normal);
    float3 ambient = float3(0.158, 0.182, 0.3);
    float3 key = float3(1.0, 1.0, 1.0)
        * max(dot(normal, normalize(float3(12, 22, 8))), 0.0) * 0.9;
    float3 fill = float3(0.42, 0.55, 1.0)
        * max(dot(normal, normalize(float3(-16, -8, -10))), 0.0) * 0.35;
    float3 lit = input.color.rgb * (ambient + key + fill + 0.18);
    float3 viewHalf = normalize(normalize(float3(12, 22, 8))
        + normalize(-input.worldPosition));
    float specular = pow(max(dot(normal, viewHalf), 0.0), 40.0) * 0.5;
    lit += specular;
    float fog = 1.0 - exp(-0.009 * 0.009 * input.depth * input.depth);
    lit = mix(lit, float3(7.0, 12.0, 25.0) / 255.0, clamp(fog, 0.0, 1.0));
    return float4(lit, input.color.a * input.axialAlpha);
}

struct StarVertex {
    float3 position;
    float4 color;
};

vertex FragmentInput starVertex(uint vertexID [[vertex_id]],
                                device const StarVertex *stars [[buffer(0)]],
                                constant Uniforms &uniforms [[buffer(1)]]) {
    StarVertex star = stars[vertexID];
    float3 relative = star.position - uniforms.cameraPosition.xyz;
    float depth = max(uniforms.nearPlane,
        dot(relative, -uniforms.cameraDirection.xyz));
    FragmentInput output;
    output.position = float4(
        dot(relative, uniforms.cameraRight.xyz) * uniforms.projectionScale
            / (uniforms.aspect * depth) * depth,
        dot(relative, uniforms.cameraUp.xyz) * uniforms.projectionScale / depth * depth,
        uniforms.farPlane / (uniforms.farPlane - uniforms.nearPlane) * depth
            - uniforms.farPlane * uniforms.nearPlane
            / (uniforms.farPlane - uniforms.nearPlane),
        depth);
    output.pointSize = 1.35;
    output.normal = float3(0, 0, 1);
    output.worldPosition = star.position;
    output.color = star.color;
    output.depth = depth;
    output.axialAlpha = 1.0;
    return output;
}

fragment float4 starFragment(FragmentInput input [[stage_in]]) {
    return input.color;
}
