#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <ScreenSaver/ScreenSaver.h>
#import <simd/simd.h>

enum {
    VECTOR_SEPARATION = 1 << 0,
    VECTOR_ALIGNMENT = 1 << 1,
    VECTOR_COHESION = 1 << 2,
    VECTOR_LEADER = 1 << 3,
    VECTOR_LOVER = 1 << 4,
    VECTOR_CENTROID = 1 << 5,
    VECTOR_ORIGIN = 1 << 6,
    VECTOR_DISTURBANCE = 1 << 7,
};

typedef struct {
    simd_float4 position;
    simd_float4 previousPosition;
    simd_float4 velocity;
    simd_float4 previousVelocity;
    float turnFactor;
    float accelerationFactor;
    int lover;
} SwarmAgent;

typedef struct {
    simd_float3 position;
    simd_float3 normal;
} MeshVertex;

typedef struct {
    simd_float4 position;
    simd_float4 velocity;
    simd_float4 color;
    float scale;
    float shape;
    float padding[2];
} InstanceData;

typedef struct {
    simd_float4 cameraPosition;
    simd_float4 cameraDirection;
    simd_float4 cameraRight;
    simd_float4 cameraUp;
    float aspect;
    float projectionScale;
    float nearPlane;
    float farPlane;
} SwarmUniforms;

typedef struct {
    simd_float3 position;
    simd_float4 color;
} StarVertex;

typedef struct {
    int32_t x, y, z, w;
    int head;
    BOOL occupied;
} GridBucket;

static const NSUInteger kAgentCount = 500;
static const float kMinSpeed = 1.5f;
static const float kMaxSpeed = 4.0f;
static const float kNeighborRadius = 12.0f;
static const float kSeparationRadius = 4.0f;
static const float kTurnRadius = 20.0f;
static const float kAcceleration = 2.5f;
static const float kDisturbanceStrength = 2.0f;
static const NSUInteger kGridCapacity = 32768;

@interface SwarmMetalScreenSaverView : ScreenSaverView <MTKViewDelegate>
@property(nonatomic, strong) MTKView *metalView;
@property(nonatomic, strong) id<MTLDevice> device;
@property(nonatomic, strong) id<MTLCommandQueue> commandQueue;
@property(nonatomic, strong) id<MTLRenderPipelineState> pipeline;
@property(nonatomic, strong) id<MTLRenderPipelineState> starPipeline;
@property(nonatomic, strong) id<MTLDepthStencilState> depthState;
@property(nonatomic, strong) id<MTLDepthStencilState> translucentDepthState;
@property(nonatomic, strong) id<MTLBuffer> coneBuffer;
@property(nonatomic, strong) id<MTLBuffer> sphereBuffer;
@property(nonatomic, strong) id<MTLBuffer> coneInstances;
@property(nonatomic, strong) id<MTLBuffer> sphereInstances;
@property(nonatomic, strong) id<MTLBuffer> uniformBuffer;
@property(nonatomic, strong) id<MTLBuffer> starBuffer;
@property(nonatomic, copy) NSString *errorMessage;
@property(nonatomic) BOOL started;
@property(nonatomic) NSUInteger coneInstanceCount;
@property(nonatomic) NSUInteger sphereInstanceCount;
@property(nonatomic) NSUInteger coneVertexCount;
@property(nonatomic) NSUInteger sphereVertexCount;
@property(nonatomic) double simulationAccumulator;
@property(nonatomic) double previousTimestamp;
@property(nonatomic) double frameSampleSeconds;
@property(nonatomic) double adaptiveSimulationScale;
@property(nonatomic) NSUInteger frameSampleCount;
@property(nonatomic) NSUInteger warmupFrames;
@property(nonatomic) double leaderTime;
@property(nonatomic) double randomizeAccumulator;
@property(nonatomic) double disturbanceCountdown;
@property(nonatomic) BOOL disturbanceActive;
@property(nonatomic) double disturbanceAge;
@property(nonatomic) NSUInteger movementFlags;
@property(nonatomic) simd_float3 smoothedCentroid;
@property(nonatomic) simd_float4 disturbanceDirection;
@property(nonatomic) simd_float4 disturbanceCenter;
@property(nonatomic) simd_float4 leaderPhases;
@property(nonatomic) simd_float4 leaderRates;
@property(nonatomic) SwarmAgent *agents;
@property(nonatomic) simd_float4 *steering;
@property(nonatomic) GridBucket *grid;
@property(nonatomic) int *gridNext;
@end

@implementation SwarmMetalScreenSaverView

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview {
    self = [super initWithFrame:frame isPreview:isPreview];
    if (!self) return nil;
    self.animationTimeInterval = 1.0 / 30.0;
    self.adaptiveSimulationScale = 1;
    self.warmupFrames = 30;
    self.movementFlags = VECTOR_SEPARATION | VECTOR_ALIGNMENT | VECTOR_LEADER | VECTOR_LOVER | VECTOR_ORIGIN;
    self.agents = calloc(kAgentCount, sizeof(SwarmAgent));
    self.steering = calloc(kAgentCount, sizeof(simd_float4));
    self.grid = calloc(kGridCapacity, sizeof(GridBucket));
    self.gridNext = malloc(kAgentCount * sizeof(int));
    self.device = MTLCreateSystemDefaultDevice();
    if (!self.device) {
        self.errorMessage = @"No Metal device is available.";
        return self;
    }
    self.commandQueue = [self.device newCommandQueue];
    self.metalView = [[MTKView alloc] initWithFrame:self.bounds device:self.device];
    self.metalView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.metalView.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    self.metalView.depthStencilPixelFormat = MTLPixelFormatDepth32Float;
    self.metalView.sampleCount = 4;
    self.metalView.clearColor = MTLClearColorMake(7.0 / 255.0, 12.0 / 255.0, 25.0 / 255.0, 1);
    self.metalView.paused = YES;
    self.metalView.enableSetNeedsDisplay = YES;
    self.metalView.delegate = self;
    [self addSubview:self.metalView];
    [self createPipeline];
    [self createGeometry];
    [self resetSwarm];
    return self;
}

- (void)dealloc {
    free(_agents);
    free(_steering);
    free(_grid);
    free(_gridNext);
}

- (void)createPipeline {
    NSError *error = nil;
    NSURL *sourceURL = [[NSBundle bundleForClass:self.class] URLForResource:@"Shaders" withExtension:@"metal"];
    NSString *source = [NSString stringWithContentsOfURL:sourceURL
        encoding:NSUTF8StringEncoding error:&error];
    id<MTLLibrary> library = source ? [self.device newLibraryWithSource:source options:nil error:&error] : nil;
    if (!library) {
        self.errorMessage = [NSString stringWithFormat:@"Cannot load Metal shaders: %@", error.localizedDescription];
        return;
    }
    id<MTLFunction> vertex = [library newFunctionWithName:@"swarmVertex"];
    id<MTLFunction> fragment = [library newFunctionWithName:@"swarmFragment"];
    id<MTLFunction> starVertex = [library newFunctionWithName:@"starVertex"];
    id<MTLFunction> starFragment = [library newFunctionWithName:@"starFragment"];
    MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
    descriptor.vertexFunction = vertex;
    descriptor.fragmentFunction = fragment;
    descriptor.colorAttachments[0].pixelFormat = self.metalView.colorPixelFormat;
    descriptor.depthAttachmentPixelFormat = self.metalView.depthStencilPixelFormat;
    descriptor.rasterSampleCount = self.metalView.sampleCount;
    descriptor.colorAttachments[0].blendingEnabled = YES;
    descriptor.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    descriptor.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    descriptor.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    descriptor.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    descriptor.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    descriptor.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    self.pipeline = [self.device newRenderPipelineStateWithDescriptor:descriptor error:&error];
    if (!self.pipeline) self.errorMessage = [NSString stringWithFormat:@"Cannot create Metal pipeline: %@", error.localizedDescription];
    MTLRenderPipelineDescriptor *starDescriptor = [descriptor copy];
    starDescriptor.vertexFunction = starVertex;
    starDescriptor.fragmentFunction = starFragment;
    starDescriptor.colorAttachments[0].blendingEnabled = YES;
    self.starPipeline = [self.device newRenderPipelineStateWithDescriptor:starDescriptor error:&error];
    if (!self.starPipeline) self.errorMessage = [NSString stringWithFormat:@"Cannot create star pipeline: %@", error.localizedDescription];
    MTLDepthStencilDescriptor *depth = [[MTLDepthStencilDescriptor alloc] init];
    depth.depthCompareFunction = MTLCompareFunctionLessEqual;
    depth.depthWriteEnabled = YES;
    self.depthState = [self.device newDepthStencilStateWithDescriptor:depth];
    depth.depthWriteEnabled = NO;
    self.translucentDepthState = [self.device newDepthStencilStateWithDescriptor:depth];
}

- (void)addMeshVertex:(MeshVertex)vertex to:(NSMutableData *)data {
    [data appendBytes:&vertex length:sizeof(vertex)];
}

- (void)createGeometry {
    NSMutableData *cone = [NSMutableData data];
    const int coneSegments = 7;
    const float coneRadius = 0.32f;
    const float coneHeight = 1.15f;
    for (int segment = 0; segment < coneSegments; segment++) {
        float a = segment * 2 * M_PI / coneSegments;
        float b = (segment + 1) * 2 * M_PI / coneSegments;
        simd_float3 tip = {0, coneHeight * 0.5f, 0};
        simd_float3 p1 = {cosf(a) * coneRadius, -coneHeight * 0.5f, sinf(a) * coneRadius};
        simd_float3 p2 = {cosf(b) * coneRadius, -coneHeight * 0.5f, sinf(b) * coneRadius};
        simd_float3 n1 = simd_normalize((simd_float3){cosf(a), coneRadius / coneHeight, sinf(a)});
        simd_float3 n2 = simd_normalize((simd_float3){cosf(b), coneRadius / coneHeight, sinf(b)});
        simd_float3 nTip = simd_normalize(n1 + n2);
        [self addMeshVertex:(MeshVertex){tip, nTip} to:cone];
        [self addMeshVertex:(MeshVertex){p1, n1} to:cone];
        [self addMeshVertex:(MeshVertex){p2, n2} to:cone];
        simd_float3 center = {0, -coneHeight * 0.5f, 0};
        [self addMeshVertex:(MeshVertex){center, {0, -1, 0}} to:cone];
        [self addMeshVertex:(MeshVertex){p2, {0, -1, 0}} to:cone];
        [self addMeshVertex:(MeshVertex){p1, {0, -1, 0}} to:cone];
    }
    self.coneVertexCount = cone.length / sizeof(MeshVertex);
    self.coneBuffer = [self.device newBufferWithBytes:cone.bytes length:cone.length options:MTLResourceStorageModeShared];

    NSMutableData *sphere = [NSMutableData data];
    const int longitude = 10;
    const int latitude = 8;
    const float radius = 0.26f;
    simd_float3 (^spherePoint)(int, int) = ^(int lon, int lat) {
        float theta = lon * 2.0f * M_PI / longitude;
        float phi = lat * M_PI / latitude;
        simd_float3 normal = {sinf(phi) * cosf(theta), cosf(phi), sinf(phi) * sinf(theta)};
        return normal * radius;
    };
    for (int lon = 0; lon < longitude; lon++) {
        for (int lat = 0; lat < latitude; lat++) {
            simd_float3 p00 = spherePoint(lon, lat);
            simd_float3 p01 = spherePoint(lon + 1, lat);
            simd_float3 p10 = spherePoint(lon, lat + 1);
            simd_float3 p11 = spherePoint(lon + 1, lat + 1);
            simd_float3 n00 = simd_normalize(p00), n01 = simd_normalize(p01);
            simd_float3 n10 = simd_normalize(p10), n11 = simd_normalize(p11);
            [self addMeshVertex:(MeshVertex){p00, n00} to:sphere];
            [self addMeshVertex:(MeshVertex){p10, n10} to:sphere];
            [self addMeshVertex:(MeshVertex){p11, n11} to:sphere];
            [self addMeshVertex:(MeshVertex){p00, n00} to:sphere];
            [self addMeshVertex:(MeshVertex){p11, n11} to:sphere];
            [self addMeshVertex:(MeshVertex){p01, n01} to:sphere];
        }
    }
    self.sphereVertexCount = sphere.length / sizeof(MeshVertex);
    self.sphereBuffer = [self.device newBufferWithBytes:sphere.bytes length:sphere.length options:MTLResourceStorageModeShared];
    self.coneInstances = [self.device newBufferWithLength:kAgentCount * sizeof(InstanceData)
        options:MTLResourceStorageModeShared];
    self.sphereInstances = [self.device newBufferWithLength:kAgentCount * sizeof(InstanceData)
        options:MTLResourceStorageModeShared];
    self.uniformBuffer = [self.device newBufferWithLength:sizeof(SwarmUniforms)
        options:MTLResourceStorageModeShared];

    StarVertex stars[300];
    for (NSUInteger index = 0; index < 300; index++) {
        float radiusStar = 35 + randUnit() * 110;
        stars[index] = (StarVertex){randomDirection4().xyz * radiusStar,
            {0.56f, 0.68f, 1.0f, 0.35f}};
    }
    self.starBuffer = [self.device newBufferWithBytes:stars length:sizeof(stars)
        options:MTLResourceStorageModeShared];
}

static inline float randUnit(void) {
    static uint32_t state = 0x4d595df4u;
    state = state * 1664525u + 1013904223u;
    return (state & 0xffffffu) / 16777216.0f;
}

static inline float length4(simd_float4 value) {
    return simd_length(value);
}

static inline simd_float4 normalize4(simd_float4 value) {
    float length = length4(value);
    return length > 1e-7f ? value / length : (simd_float4)0;
}

static simd_float4 randomDirection4(void) {
    float x1 = fmaxf(FLT_EPSILON, randUnit());
    float y1 = randUnit();
    float x2 = fmaxf(FLT_EPSILON, randUnit());
    float y2 = randUnit();
    float m1 = sqrtf(-2.0f * logf(x1));
    float m2 = sqrtf(-2.0f * logf(x2));
    return normalize4((simd_float4){
        m1 * cosf(2 * M_PI * y1), m1 * sinf(2 * M_PI * y1),
        m2 * cosf(2 * M_PI * y2), m2 * sinf(2 * M_PI * y2)
    });
}

- (void)resetSwarm {
    self.started = NO;
    self.simulationAccumulator = 0;
    self.frameSampleSeconds = 0;
    self.frameSampleCount = 0;
    self.adaptiveSimulationScale = 1;
    self.warmupFrames = 30;
    self.randomizeAccumulator = 0;
    self.leaderTime = 0;
    self.disturbanceCountdown = 15.0 + randUnit() * 15.0;
    self.disturbanceActive = NO;
    self.disturbanceAge = 0;
    for (NSUInteger index = 0; index < kAgentCount; index++) {
        simd_float4 position = {
            (randUnit() * 2 - 1) * 18, (randUnit() * 2 - 1) * 18,
            (randUnit() * 2 - 1) * 18, (randUnit() * 2 - 1) * 18
        };
        simd_float4 velocity = randomDirection4() * (kMinSpeed + randUnit() * (kMaxSpeed - kMinSpeed));
        self.agents[index].position = self.agents[index].previousPosition = position;
        self.agents[index].velocity = self.agents[index].previousVelocity = velocity;
        self.agents[index].turnFactor = 0.2f + randUnit() * 1.6f;
        self.agents[index].accelerationFactor = 0.2f + randUnit() * 1.6f;
    }
    NSInteger *chain = malloc(kAgentCount * sizeof(NSInteger));
    for (NSUInteger index = 0; index < kAgentCount; index++) chain[index] = index;
    for (NSInteger index = kAgentCount - 1; index > 0; index--) {
        NSInteger other = (NSInteger)(randUnit() * (index + 1));
        NSInteger value = chain[index]; chain[index] = chain[other]; chain[other] = value;
    }
    for (NSUInteger index = 0; index < kAgentCount; index++) {
        self.agents[chain[index]].lover = (int)chain[(index + 1) % kAgentCount];
    }
    free(chain);
    self.leaderPhases = (simd_float4){randUnit() * 2 * M_PI, randUnit() * 2 * M_PI,
        randUnit() * 2 * M_PI, randUnit() * 2 * M_PI};
    self.leaderRates = (simd_float4){
        0.12f * (0.6f + randUnit() * 0.8f), 0.12f * (0.6f + randUnit() * 0.8f),
        0.12f * (0.6f + randUnit() * 0.8f), 0.12f * (0.6f + randUnit() * 0.8f)
    };
    simd_float3 centroid = 0;
    for (NSUInteger index = 0; index < kAgentCount; index++) centroid += self.agents[index].position.xyz;
    self.smoothedCentroid = centroid / kAgentCount;
}

- (void)startAnimation {
    [super startAnimation];
    if (self.started) return;
    self.started = YES;
    self.previousTimestamp = CACurrentMediaTime();
    [self.metalView draw];
}

- (void)stopAnimation {
    self.started = NO;
    [super stopAnimation];
}

- (simd_float4)leaderTarget {
    simd_float4 angle = self.leaderPhases + self.leaderTime * self.leaderRates;
    return 6.0f * (simd_float4){sinf(angle.x), sinf(angle.y), sinf(angle.z), sinf(angle.w)};
}

static simd_float4 limitVector(simd_float4 vector) {
    float length = length4(vector);
    return length > 1 ? vector / length : vector;
}

static simd_float4 softAttraction(simd_float4 position, simd_float4 target, float radius, float ramp) {
    simd_float4 offset = target - position;
    float distance = length4(offset);
    if (distance <= radius) return 0;
    return offset * (fminf(1.0f, (distance - radius) / ramp) / distance);
}

static simd_float4 followSteering(SwarmAgent *agent, SwarmAgent *target) {
    simd_float4 desired = target->velocity + (target->position - agent->position) / 6.0f;
    float speed = length4(desired);
    if (speed > kMaxSpeed) desired *= kMaxSpeed / speed;
    return limitVector(desired - agent->velocity);
}

static inline uint32_t gridHash(int32_t x, int32_t y, int32_t z, int32_t w) {
    uint32_t hash = (uint32_t)x * 73856093u;
    hash ^= (uint32_t)y * 19349663u;
    hash ^= (uint32_t)z * 83492791u;
    hash ^= (uint32_t)w * 2654435761u;
    return hash;
}

- (GridBucket *)findGridBucketX:(int32_t)x y:(int32_t)y z:(int32_t)z
                            w:(int32_t)w occupiedOnly:(BOOL)occupiedOnly {
    NSUInteger slot = gridHash(x, y, z, w) & (kGridCapacity - 1);
    for (NSUInteger probe = 0; probe < kGridCapacity; probe++) {
        GridBucket *bucket = &self.grid[(slot + probe) & (kGridCapacity - 1)];
        if (!bucket->occupied) return occupiedOnly ? NULL : bucket;
        if (bucket->x == x && bucket->y == y && bucket->z == z && bucket->w == w) return bucket;
    }
    return NULL;
}

- (void)rebuildNeighborGrid {
    memset(self.grid, 0, kGridCapacity * sizeof(GridBucket));
    for (NSInteger index = 0; index < (NSInteger)kAgentCount; index++) {
        simd_float4 position = self.agents[index].position;
        int32_t x = (int32_t)floorf(position.x / kNeighborRadius);
        int32_t y = (int32_t)floorf(position.y / kNeighborRadius);
        int32_t z = (int32_t)floorf(position.z / kNeighborRadius);
        int32_t w = (int32_t)floorf(position.w / kNeighborRadius);
        GridBucket *bucket = [self findGridBucketX:x y:y z:z w:w occupiedOnly:NO];
        if (!bucket) continue;
        if (!bucket->occupied) {
            bucket->x = x; bucket->y = y; bucket->z = z; bucket->w = w;
            bucket->head = -1; bucket->occupied = YES;
        }
        self.gridNext[index] = bucket->head;
        bucket->head = (int)index;
    }
}

- (void)stepSimulation:(float)dt {
    self.randomizeAccumulator += dt;
    while (self.randomizeAccumulator >= 40.0) {
        self.randomizeAccumulator -= 40.0;
        NSUInteger vector = 1u << (NSUInteger)(randUnit() * 8);
        self.movementFlags ^= vector;
    }
    for (NSUInteger index = 0; index < kAgentCount; index++) {
        self.agents[index].previousPosition = self.agents[index].position;
        self.agents[index].previousVelocity = self.agents[index].velocity;
    }
    self.leaderTime += dt;
    simd_float4 centroid = 0;
    for (NSUInteger index = 0; index < kAgentCount; index++) centroid += self.agents[index].position;
    centroid /= kAgentCount;
    if (self.movementFlags & VECTOR_DISTURBANCE) {
        self.disturbanceCountdown -= dt;
        if (self.disturbanceActive) {
            self.disturbanceAge += dt;
            if (self.disturbanceAge >= 15.0) self.disturbanceActive = NO;
        }
        if (!self.disturbanceActive && self.disturbanceCountdown <= 0) {
            self.disturbanceActive = YES;
            self.disturbanceAge = 0;
            self.disturbanceDirection = randomDirection4();
            self.disturbanceCountdown = 15.0 + randUnit() * 15.0;
        }
        if (self.disturbanceActive) {
            self.disturbanceCenter = centroid + self.disturbanceDirection
                * (self.disturbanceAge - 7.5f) * 4.0f;
        }
    }
    BOOL needsNeighbors = self.movementFlags & (VECTOR_SEPARATION | VECTOR_ALIGNMENT | VECTOR_COHESION);
    if (needsNeighbors) [self rebuildNeighborGrid];
    for (NSUInteger index = 0; index < kAgentCount; index++) {
        SwarmAgent *agent = &self.agents[index];
        simd_float4 separation = 0, alignment = 0, cohesion = 0;
        NSUInteger neighbors = 0;
        if (needsNeighbors) {
            int32_t cellX = (int32_t)floorf(agent->position.x / kNeighborRadius);
            int32_t cellY = (int32_t)floorf(agent->position.y / kNeighborRadius);
            int32_t cellZ = (int32_t)floorf(agent->position.z / kNeighborRadius);
            int32_t cellW = (int32_t)floorf(agent->position.w / kNeighborRadius);
            for (int dx = -1; dx <= 1; dx++) for (int dy = -1; dy <= 1; dy++)
                for (int dz = -1; dz <= 1; dz++) for (int dw = -1; dw <= 1; dw++) {
                    GridBucket *bucket = [self findGridBucketX:cellX + dx y:cellY + dy
                        z:cellZ + dz w:cellW + dw occupiedOnly:YES];
                    for (int other = bucket ? bucket->head : -1; other >= 0; other = self.gridNext[other]) {
                        if ((NSUInteger)other == index) continue;
                        simd_float4 offset = agent->position - self.agents[other].position;
                        float distanceSquared = simd_dot(offset, offset);
                        if (distanceSquared > kNeighborRadius * kNeighborRadius) continue;
                        neighbors++;
                        alignment += self.agents[other].velocity;
                        cohesion += self.agents[other].position;
                        if (distanceSquared < 1e-6f) {
                            NSUInteger axis = (index + (NSUInteger)other) % 4;
                            separation[axis] += index < (NSUInteger)other ? -1.0f : 1.0f;
                        } else if (distanceSquared < kSeparationRadius * kSeparationRadius) {
                            separation += offset / distanceSquared;
                        }
                    }
                }
        }
        if (neighbors) {
            separation = normalize4(separation);
            alignment = alignment / neighbors - agent->velocity;
            cohesion = (cohesion / neighbors - agent->position) * (kMaxSpeed / kNeighborRadius);
        }
        simd_float4 combined = 0;
        NSUInteger count = 0;
#define ADD_VECTOR(enabled, value) do { if (self.movementFlags & (enabled)) { combined += limitVector((value)); count++; } } while (0)
        ADD_VECTOR(VECTOR_SEPARATION, separation);
        ADD_VECTOR(VECTOR_ALIGNMENT, alignment);
        ADD_VECTOR(VECTOR_COHESION, cohesion);
        if (self.movementFlags & VECTOR_LEADER) {
            if (index == 0) {
                simd_float4 desired = normalize4([self leaderTarget] - agent->position) * 2.2f;
                combined += limitVector(desired - agent->velocity);
            } else {
                combined += followSteering(agent, &self.agents[0]);
            }
            count++;
        }
        ADD_VECTOR(VECTOR_LOVER, followSteering(agent, &self.agents[agent->lover]));
        ADD_VECTOR(VECTOR_CENTROID, softAttraction(agent->position, centroid, 12, 12));
        ADD_VECTOR(VECTOR_ORIGIN, softAttraction(agent->position, 0, 25, 20));
#undef ADD_VECTOR
        if (self.movementFlags & VECTOR_DISTURBANCE) count++;
        if ((self.movementFlags & VECTOR_DISTURBANCE) && self.disturbanceActive) {
            simd_float4 offset = agent->position - self.disturbanceCenter;
            float distance = length4(offset);
            if (distance < 60) {
                float fadeDuration = 3.0f;
                float fade = fminf(1.0f, fminf(self.disturbanceAge / fadeDuration,
                    (15.0f - self.disturbanceAge) / fadeDuration));
                float envelope = fade * fade * (3 - 2 * fade);
                float edge = fmaxf(0, 2 * distance / 60.0f - 1);
                float falloff = 1 - edge * edge * (3 - 2 * edge);
                combined += normalize4(offset) * envelope * falloff * kDisturbanceStrength;
            }
        }
        self.steering[index] = count ? limitVector(combined / count) : 0;
    }
    int substeps = (int)ceilf(dt / 0.05f);
    float step = dt / fmaxf(1, substeps);
    for (int substep = 0; substep < substeps; substep++) {
        for (NSUInteger index = 0; index < kAgentCount; index++) {
            SwarmAgent *agent = &self.agents[index];
            float oldSpeed = length4(agent->velocity);
            simd_float4 direction = oldSpeed > 1e-7f ? agent->velocity / oldSpeed : randomDirection4();
            agent->velocity += self.steering[index] * (kAcceleration * agent->accelerationFactor) * step;
            float acceleratedSpeed = length4(agent->velocity);
            simd_float4 desired = acceleratedSpeed > 1e-7f ? agent->velocity / acceleratedSpeed : direction;
            float maxTurn = fmaxf(oldSpeed, acceleratedSpeed) / (kTurnRadius * agent->turnFactor) * step;
            float dot = simd_clamp(simd_dot(direction, desired), -1.0f, 1.0f);
            float angle = acosf(dot);
            if (angle > maxTurn) {
                simd_float4 tangent = normalize4(desired - direction * dot);
                direction = direction * cosf(maxTurn) + tangent * sinf(maxTurn);
            } else {
                direction = desired;
            }
            float speed = simd_clamp(acceleratedSpeed, kMinSpeed, kMaxSpeed);
            agent->velocity = normalize4(direction) * speed;
            agent->position += agent->velocity * step;
        }
    }
}

- (void)benchmarkSimulationSteps {
    for (NSUInteger index = 0; index < 100; index++) [self stepSimulation:0.1f];
}

- (void)animateOneFrame {
    if (!self.started || self.errorMessage) return;
    double now = CACurrentMediaTime();
    double rawDelta = fmax(0, now - self.previousTimestamp);
    float realDelta = fminf(0.05f, rawDelta);
    self.previousTimestamp = now;
    if (rawDelta > 0 && rawDelta <= 0.25) {
        if (self.warmupFrames) {
            self.warmupFrames--;
        } else {
            self.frameSampleSeconds += rawDelta;
            self.frameSampleCount++;
            if (self.frameSampleSeconds >= 1.0) {
                double measuredFps = self.frameSampleCount / self.frameSampleSeconds;
                double targetScale;
                if (measuredFps < 30) {
                    targetScale = fmax(0.25, self.adaptiveSimulationScale
                        * sqrt(measuredFps / 30.0));
                } else {
                    targetScale = fmin(1.0, self.adaptiveSimulationScale + 0.05);
                }
                self.adaptiveSimulationScale +=
                    (targetScale - self.adaptiveSimulationScale) * 0.5;
                self.frameSampleSeconds = 0;
                self.frameSampleCount = 0;
            }
        }
    }
    self.simulationAccumulator += realDelta * 10.0 * self.adaptiveSimulationScale;
    while (self.simulationAccumulator >= 0.1 - 1e-10) {
        [self stepSimulation:0.1f];
        self.simulationAccumulator -= 0.1;
    }
    [self.metalView draw];
}

- (NSNumber *)adaptiveSimulationScaleForFrameIntervals:(NSArray<NSNumber *> *)intervals {
    self.adaptiveSimulationScale = 1;
    self.frameSampleSeconds = 0;
    self.frameSampleCount = 0;
    self.warmupFrames = 30;
    for (NSNumber *value in intervals) {
        double rawDelta = value.doubleValue;
        if (rawDelta <= 0 || rawDelta > 0.25) continue;
        if (self.warmupFrames) {
            self.warmupFrames--;
            continue;
        }
        self.frameSampleSeconds += rawDelta;
        self.frameSampleCount++;
        if (self.frameSampleSeconds < 1.0) continue;
        double measuredFps = self.frameSampleCount / self.frameSampleSeconds;
        double target = measuredFps < 30
            ? fmax(0.25, self.adaptiveSimulationScale * sqrt(measuredFps / 30.0))
            : fmin(1.0, self.adaptiveSimulationScale + 0.05);
        self.adaptiveSimulationScale += (target - self.adaptiveSimulationScale) * 0.5;
        self.frameSampleSeconds = 0;
        self.frameSampleCount = 0;
    }
    return @(self.adaptiveSimulationScale);
}

static simd_float4 hslColor(float hue, float saturation, float lightness) {
    float c = (1 - fabsf(2 * lightness - 1)) * saturation;
    float h = fmodf(hue, 1) * 6;
    float x = c * (1 - fabsf(fmodf(h, 2) - 1));
    simd_float3 rgb;
    if (h < 1) rgb = (simd_float3){c, x, 0};
    else if (h < 2) rgb = (simd_float3){x, c, 0};
    else if (h < 3) rgb = (simd_float3){0, c, x};
    else if (h < 4) rgb = (simd_float3){0, x, c};
    else if (h < 5) rgb = (simd_float3){x, 0, c};
    else rgb = (simd_float3){c, 0, x};
    rgb += lightness - c / 2;
    return simd_make_float4(rgb, 1);
}

- (void)drawInMTKView:(MTKView *)view {
    if (self.errorMessage || !self.pipeline || !self.starPipeline) return;
    float aspect = view.drawableSize.width / MAX(view.drawableSize.height, 1.0);
    float interpolation = fmin(1, self.simulationAccumulator / 0.1);
    float minW = FLT_MAX, maxW = -FLT_MAX;
    simd_float3 targetCentroid = 0;
    simd_float3 outward = simd_normalize(simd_make_float3(
        sinf(M_PI / 3) * sinf(M_PI / 4),
        cosf(M_PI / 3),
        sinf(M_PI / 3) * cosf(M_PI / 4)));
    simd_float3 right = simd_normalize(simd_cross(simd_make_float3(0, 1, 0), outward));
    simd_float3 up = simd_cross(outward, right);
    for (NSUInteger index = 0; index < kAgentCount; index++) {
        float w = fabsf(simd_mix(self.agents[index].previousPosition,
            self.agents[index].position, interpolation).w);
        minW = fminf(minW, w); maxW = fmaxf(maxW, w);
        simd_float4 p = simd_mix(self.agents[index].previousPosition,
            self.agents[index].position, interpolation);
        targetCentroid += p.xyz;
    }
    targetCentroid /= kAgentCount;
    self.smoothedCentroid = simd_mix(self.smoothedCentroid, targetCentroid,
        1 - expf(-4 * 1.0f / 30.0f));
    SwarmUniforms *uniforms = self.uniformBuffer.contents;
    uniforms->cameraPosition = simd_make_float4(self.smoothedCentroid + outward * 48.0f, 1);
    uniforms->cameraDirection = simd_make_float4(outward, 0);
    uniforms->cameraRight = simd_make_float4(right, 0);
    uniforms->cameraUp = simd_make_float4(up, 0);
    uniforms->aspect = aspect;
    uniforms->projectionScale = 1.0f / tanf(55 * M_PI / 360.0f);
    uniforms->nearPlane = 0.1f;
    uniforms->farPlane = 3000.0f;

    self.coneInstanceCount = 0;
    self.sphereInstanceCount = 0;
    InstanceData *cones = self.coneInstances.contents;
    InstanceData *spheres = self.sphereInstances.contents;
    for (NSUInteger index = 0; index < kAgentCount; index++) {
        simd_float4 position = simd_mix(self.agents[index].previousPosition,
            self.agents[index].position, interpolation);
        simd_float4 velocity = simd_mix(self.agents[index].previousVelocity,
            self.agents[index].velocity, interpolation);
        float normalizedW = maxW - minW > 1e-6f ? (fabsf(position.w) - minW) / (maxW - minW) : 0.5f;
        simd_float4 color = hslColor(0.78f * (1 - normalizedW), 0.9f, 0.58f);
        InstanceData instance = {
            simd_make_float4(position.xyz, 1), simd_make_float4(velocity.xyz, 0),
            color, 1, 0, {0, 0}
        };
        if (simd_length(velocity.xyz) >= 0.08f) {
            cones[self.coneInstanceCount++] = instance;
        } else {
            instance.shape = 1;
            spheres[self.sphereInstanceCount++] = instance;
        }
    }
    id<MTLCommandBuffer> commandBuffer = [self.commandQueue commandBuffer];
    MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    if (!pass || !drawable) return;
    id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    [encoder setDepthStencilState:self.depthState];
    [encoder setRenderPipelineState:self.starPipeline];
    [encoder setVertexBuffer:self.starBuffer offset:0 atIndex:0];
    [encoder setVertexBuffer:self.uniformBuffer offset:0 atIndex:1];
    [encoder drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:300];
    [encoder setRenderPipelineState:self.pipeline];
    [encoder setVertexBuffer:self.uniformBuffer offset:0 atIndex:2];
    if (self.coneInstanceCount) {
        [encoder setDepthStencilState:self.translucentDepthState];
        [encoder setVertexBuffer:self.coneBuffer offset:0 atIndex:0];
        [encoder setVertexBuffer:self.coneInstances offset:0 atIndex:1];
        [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0
            vertexCount:self.coneVertexCount instanceCount:self.coneInstanceCount];
    }
    if (self.sphereInstanceCount) {
        [encoder setDepthStencilState:self.depthState];
        [encoder setVertexBuffer:self.sphereBuffer offset:0 atIndex:0];
        [encoder setVertexBuffer:self.sphereInstances offset:0 atIndex:1];
        [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0
            vertexCount:self.sphereVertexCount instanceCount:self.sphereInstanceCount];
    }
    [encoder endEncoding];
    [commandBuffer presentDrawable:drawable];
    [commandBuffer commit];
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    (void)view; (void)size;
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    if (self.errorMessage) {
        [NSColor.blackColor setFill];
        NSRectFill(dirtyRect);
        NSDictionary *attributes = @{
            NSFontAttributeName: [NSFont monospacedSystemFontOfSize:14 weight:NSFontWeightRegular],
            NSForegroundColorAttributeName: NSColor.systemPinkColor,
        };
        [self.errorMessage drawInRect:self.bounds withAttributes:attributes];
    }
}

- (BOOL)isOpaque {
    return YES;
}

@end
