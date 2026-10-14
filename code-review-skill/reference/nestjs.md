# NestJS Code Review Guide

> NestJS code review guide covering core topics: dependency injection and layered architecture, module organization, Guard/Interceptor/Pipe, DTO validation, error handling, circular dependencies, and testing patterns.

## Table of Contents

- [Dependency Injection & Layered Architecture](#dependency-injection--layered-architecture)
- [Module Organization](#module-organization)
- [Guard / Interceptor / Pipe](#guard--interceptor--pipe)
- [Validation Patterns (DTO)](#validation-patterns-dto)
- [Error Handling](#error-handling)
- [Circular Dependencies](#circular-dependencies)
- [Testing Patterns](#testing-patterns)
- [Review Checklist](#review-checklist)

---

## Dependency Injection & Layered Architecture

### Three-layer architecture: Controller → Service → Repository

```typescript
// ❌ Injecting the ORM directly into the Controller, skipping the Service layer
@Controller('users')
export class UsersController {
  constructor(private readonly prisma: PrismaService) {}

  @Get()
  findAll() {
    return this.prisma.user.findMany();
  }
}

// ✅ Controller → Service → Repository
@Controller('users')
export class UsersController {
  constructor(private readonly usersService: UsersService) {}

  @Get()
  findAll() {
    return this.usersService.findAll();
  }
}

@Injectable()
export class UsersService {
  constructor(private readonly usersRepo: UsersRepository) {}

  findAll() {
    return this.usersRepo.findAll();
  }
}
```

### Repositories shouldn't inject each other

```typescript
// ❌ A repository importing another repository — orchestration belongs in the Service
@Injectable()
export class OrdersRepository {
  constructor(private readonly usersRepository: UsersRepository) {}
}

// ✅ Cross-repository orchestration done in the Service
@Injectable()
export class OrdersService {
  constructor(
    private readonly ordersRepo: OrdersRepository,
    private readonly usersRepo: UsersRepository,
  ) {}
}
```

### God Service: split when there are more than 8 dependencies

```typescript
// ❌ A giant Service with 9 dependencies
@Injectable()
export class OrdersService {
  constructor(
    private readonly ordersRepo: OrdersRepository,
    private readonly usersRepo: UsersRepository,
    private readonly productsRepo: ProductsRepository,
    private readonly paymentsService: PaymentsService,
    private readonly mailerService: MailerService,
    private readonly inventoryService: InventoryService,
    private readonly discountService: DiscountService,
    private readonly taxService: TaxService,
    private readonly auditService: AuditService,
  ) {}
}

// ✅ Split into use-case services (one operation per file)
@Injectable()
export class CreateOrderService {
  constructor(
    private readonly ordersRepo: OrdersRepository,
    private readonly paymentsService: PaymentsService,
  ) {}

  async execute(dto: CreateOrderDto) { /* ... */ }
}
```

### Symbol tokens for dependency inversion

```typescript
// ❌ Depending directly on a concrete implementation — can't be replaced in tests
@Injectable()
export class UsersService {
  constructor(private readonly repo: TypeOrmUserRepository) {}
}

// ✅ Interface + Symbol token — can be swapped for an in-memory implementation
export const USER_REPOSITORY = Symbol('USER_REPOSITORY');

export interface UserRepository {
  findAll(): Promise<User[]>;
  findById(id: string): Promise<User | null>;
}

// module:
{
  provide: USER_REPOSITORY,
  useClass: TypeOrmUserRepository,
}

// service:
@Injectable()
export class UsersService {
  constructor(@Inject(USER_REPOSITORY) private readonly repo: UserRepository) {}
}
```

---

## Module Organization

### Recommended four-layer structure

```
src/
  common/         ← global technical infrastructure (Guards, Filters, Interceptors, Decorators)
  core/           ← internal infrastructure (Config, Database, Queue configuration)
  integrations/   ← external-service wrappers (Mailer, Storage, Stripe, SMS)
  modules/        ← business logic organized by domain
    [feature]/
      dtos/
      repositories/
      services/
        internal/     ← services shared within the module
        use-cases/    ← one file = one operation
      types/
      [feature].controller.ts
      [feature].module.ts
```

### Domain must be framework-agnostic

```typescript
// ❌ A domain entity depending on NestJS — can't be tested independently
import { Injectable } from '@nestjs/common';

@Injectable()
export class User {
  constructor(private readonly email: string) {}
}

// ✅ Domain is a plain class, no framework decorators
export class User {
  private constructor(private readonly email: string) {}

  static create(email: string): User {
    return new User(email);
  }
}
```

### Key rules

- `common/` must be **business-agnostic** — if it needs to know about "orders," it doesn't belong here
- `integrations/` wraps each external service; swapping SendGrid → AWS SES touches only one directory
- Use **use-case services** (one operation per file) rather than a giant `XxxService` with 15 methods

---

## Guard / Interceptor / Pipe

### Business logic shouldn't go in a Guard

```typescript
// ❌ Querying the database + business decisions in a Guard
@Injectable()
export class OrderOwnershipGuard implements CanActivate {
  constructor(private readonly prisma: PrismaService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const req = context.switchToHttp().getRequest();
    const order = await this.prisma.order.findUnique({
      where: { id: req.params.id },
    });
    if (order.userId !== req.user.id) {
      return false; // both data fetching and business-rule decisions are in the Guard
    }
    return true;
  }
}

// ✅ A Guard only does authorization checks (roles/permissions)
@Injectable()
export class RolesGuard implements CanActivate {
  constructor(private readonly reflector: Reflector) {}

  canActivate(context: ExecutionContext): boolean {
    const requiredRoles = this.reflector.getAllAndOverride<string[]>('roles', [
      context.getHandler(),
      context.getClass(),
    ]);
    if (!requiredRoles) return true;
    const { user } = context.switchToHttp().getRequest();
    return requiredRoles.some((role) => user.roles?.includes(role));
  }
}
```

### Interceptors only for cross-cutting concerns

```typescript
// ❌ Performing business logic in an Interceptor
@Injectable()
export class PricingInterceptor implements NestInterceptor {
  intercept(context: ExecutionContext, next: CallHandler) {
    // computing a discount — this isn't a cross-cutting concern!
    return next.handle().pipe(map(data => applyDiscount(data)));
  }
}

// ✅ Interceptors for logging, caching, response transformation, timing
@Injectable()
export class LoggingInterceptor implements NestInterceptor {
  intercept(context: ExecutionContext, next: CallHandler) {
    const now = Date.now();
    const req = context.switchToHttp().getRequest();
    return next.handle().pipe(
      tap(() => console.log(`${req.method} ${req.url} - ${Date.now() - now}ms`)),
    );
  }
}
```

### The global ValidationPipe must set whitelist

```typescript
// ❌ No whitelist — extra properties in the request body pass straight through
async function bootstrap() {
  const app = await NestFactory.create(AppModule);
  await app.listen(3000);
}

// ✅ Global ValidationPipe + whitelist filters unknown properties
async function bootstrap() {
  const app = await NestFactory.create(AppModule);
  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true,
      forbidNonWhitelisted: true,
      transform: true,
    }),
  );
  await app.listen(3000);
}
```

---

## Validation Patterns (DTO)

### @ValidateNested() must be paired with @Type()

```typescript
// ❌ Only @ValidateNested — nested-object validation is silently skipped!
export class CreateOrderDto {
  @ValidateNested()
  shipping: AddressDto;
}

// ✅ @ValidateNested + @Type used together
import { Type } from 'class-transformer';

export class CreateOrderDto {
  @ValidateNested()
  @Type(() => AddressDto)
  shipping: AddressDto;

  @IsArray()
  @ValidateNested({ each: true })
  @Type(() => OrderItemDto)
  items: OrderItemDto[];
}
```

### No bare any Body

```typescript
// ❌ No DTO — no validation, no type safety, no Swagger docs
@Post()
create(@Body() body: any) {
  return this.service.create(body);
}

// ✅ Create a DTO for each operation
export class CreateUserDto {
  @IsEmail()
  email: string;

  @IsString()
  @MinLength(2)
  @MaxLength(100)
  name: string;
}

@Post()
create(@Body() dto: CreateUserDto) {
  return this.service.create(dto);
}
```

### Create and Update should use different DTOs

```typescript
// ❌ PATCH also requires all fields — unreasonable API design
@Patch(':id')
update(@Body() dto: CreateUserDto) { /* all fields required */ }

// ✅ Update uses PartialType
export class UpdateUserDto extends PartialType(CreateUserDto) {}

@Patch(':id')
update(@Body() dto: UpdateUserDto) { /* all fields optional */ }
```

### Optional nested objects

```typescript
// ❌ Optional nested object missing @IsOptional
export class UpdateOrderDto {
  @ValidateNested()
  @Type(() => AddressDto)
  shipping?: AddressDto; // still tries to validate when undefined
}

// ✅ @IsOptional + @ValidateNested + @Type
export class UpdateOrderDto {
  @IsOptional()
  @ValidateNested()
  @Type(() => AddressDto)
  shipping?: AddressDto;
}
```

---

## Error Handling

### Don't swallow errors

```typescript
// ❌ catch { return null } — hides the problem; the caller can't tell "not found" from "an error occurred"
async findOne(id: string) {
  try {
    return await this.repo.findById(id);
  } catch (e) {
    return null;
  }
}

// ✅ Throw a meaningful exception
async findOne(id: string): Promise<User> {
  const user = await this.repo.findById(id);
  if (!user) {
    throw new NotFoundException(`User ${id} not found`);
  }
  return user;
}
```

### Use the built-in exception classes

```typescript
// ❌ Manually constructing the HTTP response
throw new HttpException('Bad request', 400);

// ✅ Use the semantic built-in exceptions
throw new BadRequestException('Invalid email format');
throw new NotFoundException('User not found');
throw new ConflictException('Email already taken');
throw new ForbiddenException('Insufficient permissions');
throw new UnauthorizedException('Invalid credentials');
```

### Custom exception filter

```typescript
// ✅ Global exception filter — a unified response format
@Catch()
export class AllExceptionsFilter implements ExceptionFilter {
  private readonly logger = new Logger(AllExceptionsFilter.name);

  catch(exception: unknown, host: ArgumentsHost) {
    const ctx = host.switchToHttp();
    const response = ctx.getResponse();
    const request = ctx.getRequest();

    const status =
      exception instanceof HttpException
        ? exception.getStatus()
        : HttpStatus.INTERNAL_SERVER_ERROR;

    this.logger.error(`${request.method} ${request.url} - ${status}`, exception instanceof Error ? exception.stack : '');

    response.status(status).json({
      statusCode: status,
      timestamp: new Date().toISOString(),
      path: request.url,
    });
  }
}
```

---

## Circular Dependencies

### Circular references between modules

```typescript
// ❌ Module A ↔ Module B
@Module({ imports: [UsersModule] })
export class OrdersModule {}

@Module({ imports: [OrdersModule] })
export class UsersModule {}

// ✅ Extract shared logic into a third module
@Module({
  providers: [SharedService],
  exports: [SharedService],
})
export class SharedModule {}

@Module({ imports: [SharedModule] })
export class OrdersModule {}

@Module({ imports: [SharedModule] })
export class UsersModule {}
```

### forwardRef is a last resort

```typescript
// ⚠️ forwardRef signals a design problem — prefer to redesign
@Module({
  imports: [forwardRef(() => UsersModule)],
})
export class OrdersModule {}

// ✅ Redesign to eliminate the cycle:
// 1. Extract a shared module
// 2. Use event-driven communication (EventEmitter) instead of a direct call
// 3. Lift the shared logic into a higher-level Service
```

---

## Testing Patterns

### Use-cases can be tested without NestJS

```typescript
// ✅ No NestFactory needed — just new it up
describe('CreateUserHandler', () => {
  let handler: CreateUserHandler;
  let repo: InMemoryUserRepository;

  beforeEach(() => {
    repo = new InMemoryUserRepository();
    handler = new CreateUserHandler(repo);
  });

  it('creates a user', async () => {
    const id = await handler.execute(
      new CreateUserCommand('user@example.com', 'Alice'),
    );
    expect(id).toBeDefined();
  });

  it('rejects duplicate email', async () => {
    await handler.execute(new CreateUserCommand('user@example.com', 'Alice'));
    await expect(
      handler.execute(new CreateUserCommand('user@example.com', 'Bob')),
    ).rejects.toThrow('already exists');
  });
});
```

### E2E tests should configure pipes consistently with production

```typescript
describe('UsersController (e2e)', () => {
  let app: INestApplication;

  beforeAll(async () => {
    const moduleFixture = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();

    app = moduleFixture.createNestApplication();
    // must match the global configuration in main.ts
    app.useGlobalPipes(
      new ValidationPipe({
        whitelist: true,
        forbidNonWhitelisted: true,
        transform: true,
      }),
    );
    await app.init();
  });

  it('/POST users - valid', () => {
    return request(app.getHttpServer())
      .post('/users')
      .send({ email: 'test@test.com', name: 'Test' })
      .expect(201);
  });

  it('/POST users - extra fields rejected', () => {
    return request(app.getHttpServer())
      .post('/users')
      .send({ email: 'test@test.com', name: 'Test', role: 'admin' })
      .expect(400);
  });
});
```

---

## Review Checklist

### Layered architecture

- [ ] ORM/Prisma not injected directly into the Controller
- [ ] No business logic in the Controller
- [ ] Repositories don't inject each other
- [ ] Service dependency count ≤ 8 (split into use-cases beyond that)

### Dependency injection

- [ ] Interface + Symbol token for replaceable dependencies
- [ ] No `forwardRef()` (if present, a design note must explain why)
- [ ] Scoped services not injected into a singleton

### Validation

- [ ] Every `@ValidateNested()` has a corresponding `@Type()`
- [ ] Global `ValidationPipe({ whitelist: true, forbidNonWhitelisted: true })` configured
- [ ] No `@Body() body: any` — a DTO must be used
- [ ] Create and Update use different DTOs (`PartialType`)
- [ ] Array validation uses `{ each: true }`
- [ ] Optional nested objects use `@IsOptional()` + `@ValidateNested()` + `@Type()`

### Guard / Interceptor / Pipe

- [ ] Guards only do authorization checks, don't query the database
- [ ] Interceptors only for cross-cutting concerns (logging, caching, response transformation)
- [ ] Business rules live in the Service

### Error handling

- [ ] No `catch { return null }` — throw a meaningful exception
- [ ] Use NestJS built-in exception classes
- [ ] Custom exception filters in `common/filters/`

### Modules

- [ ] No circular module references
- [ ] Domain entities have no framework decorators (`@Injectable`, etc.)
- [ ] External-service calls live in `integrations/`

### Testing

- [ ] Use-case services can be tested without NestJS
- [ ] E2E tests configure global pipes/guards consistently with production
- [ ] Domain entities have zero framework dependencies
```
