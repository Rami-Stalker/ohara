import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Patch,
  Post,
  Put,
  Query,
} from '@nestjs/common';
import { UserRole } from '@prisma/client';
import { Authorize } from '../../common/decorators/authorize.decorator';
import { AuthUser, CurrentUser } from '../../common/decorators/current-user.decorator';
import { OptionalAuth } from '../../common/decorators/optional-auth.decorator';
import { SelfScoped } from '../../common/decorators/self-scoped.decorator';
import { PaginationDto } from '../../common/dto/pagination.dto';
import { AppPermission } from '../../common/permissions';
import { AuthorizationPolicy } from '../../common/authorization/authorization.types';
import {
  AdminRentalShopQueryDto,
  AdminRentalShopStatusDto,
  CancelRentalDto,
  CompleteRentalDto,
  CreateRentalBookingDto,
  CreateRentalClosureDto,
  DeclineRentalDto,
  OwnRentalReviewsQueryDto,
  RentalBookingQueryDto,
  RentalCalendarQueryDto,
  RentalItemQueryDto,
  RentalQuoteQueryDto,
  RentalShopNoteDto,
  RentalShopQueryDto,
  ReplyToRentalReviewDto,
  RescheduleRentalDto,
  ReviewRentalDto,
  SetRentalShopMediaDto,
  UpsertRentalItemDto,
  UpsertRentalShopDto,
} from './dto/rentals.dto';
import { RentalAvailabilityService } from './rental-availability.service';
import { RentalBookingsService } from './rental-bookings.service';
import { RentalShopsService } from './rental-shops.service';

/** Running a rental shop: the wardrobe, the calendar, the counter. */
const MANAGE_RENTALS: AuthorizationPolicy = {
  action: 'manage',
  resource: 'rental',
  roles: [UserRole.SELLER, UserRole.ADMIN, UserRole.SUPER_ADMIN, UserRole.OPERATIONS_ADMIN],
  permissions: [AppPermission.rentalManage],
};

/** Renting a piece and holding the rental. Every customer holds this. */
const OWN_RENTAL: AuthorizationPolicy = {
  action: 'book',
  resource: 'rentalBooking',
  roles: [UserRole.CUSTOMER, UserRole.SELLER, UserRole.ADMIN, UserRole.SUPER_ADMIN],
  permissions: [AppPermission.rentalBook],
};

/** Operators: the directory in any state, and the word on a shop's standing. */
const ADMINISTER_RENTALS: AuthorizationPolicy = {
  action: 'moderate',
  resource: 'rental',
  roles: [UserRole.SUPER_ADMIN, UserRole.ADMIN, UserRole.OPERATIONS_ADMIN],
};

/**
 * «تأجير الفساتين والأزياء».
 *
 * Browsing is open to a guest — she is comparing dresses long before she has
 * a reason to sign up — and so is the calendar and the quote: seeing that the
 * dress is free on Thursday, and what it costs, is part of choosing it.
 * Renting needs a session.
 *
 * Literal segments are declared before `:id` so `/rentals/items` is never "the
 * shop whose slug is items".
 */
@SelfScoped(
  'the directory is public reading; owner routes resolve her own shop from the session, never from a path id',
)
@Controller('rentals')
export class RentalsController {
  constructor(
    private readonly shops: RentalShopsService,
    private readonly availability: RentalAvailabilityService,
    private readonly bookings: RentalBookingsService,
  ) {}

  // ── Browsing ────────────────────────────────────────────────────────────

  @OptionalAuth()
  @Get()
  list(@Query() query: RentalShopQueryDto) {
    return this.shops.list(query);
  }

  @OptionalAuth()
  @Get('categories')
  categories() {
    return this.shops.categories();
  }

  @OptionalAuth()
  @Get('areas')
  areas() {
    return this.shops.areas();
  }

  @OptionalAuth()
  @Get('items')
  items(@Query() query: RentalItemQueryDto) {
    return this.shops.listItems(query);
  }

  // ── Staff ───────────────────────────────────────────────────────────────

  @Authorize(ADMINISTER_RENTALS)
  @Get('admin/all')
  adminList(@Query() query: AdminRentalShopQueryDto) {
    return this.shops.listAsStaff(query);
  }

  @Authorize(ADMINISTER_RENTALS)
  @Patch('admin/:id/status')
  adminStatus(@Param('id', ParseUUIDPipe) id: string, @Body() dto: AdminRentalShopStatusDto) {
    return this.shops.setStatusAsStaff(id, dto);
  }

  // ── Her own shop ────────────────────────────────────────────────────────

  @Authorize(MANAGE_RENTALS)
  @Get('mine')
  mine(@CurrentUser('id') userId: string) {
    return this.shops.mine(userId);
  }

  @Authorize(MANAGE_RENTALS)
  @Get('mine/summary')
  summary(@CurrentUser() user: AuthUser) {
    return this.shops.summary(user);
  }

  @Authorize(MANAGE_RENTALS)
  @Get('mine/items')
  ownItems(@CurrentUser() user: AuthUser) {
    return this.shops.ownItems(user);
  }

  @Authorize(MANAGE_RENTALS)
  @Get('mine/bookings')
  queue(@CurrentUser() user: AuthUser, @Query() query: RentalBookingQueryDto) {
    return this.bookings.queue(user, query);
  }

  @Authorize(MANAGE_RENTALS)
  @Get('mine/reviews')
  ownReviews(@CurrentUser() user: AuthUser, @Query() query: OwnRentalReviewsQueryDto) {
    return this.shops.ownReviews(user, query.page, query.limit, query.unanswered ?? false);
  }

  @Authorize(MANAGE_RENTALS)
  @Put()
  upsert(@CurrentUser() user: AuthUser, @Body() dto: UpsertRentalShopDto) {
    return this.shops.upsert(user, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Put('media')
  setMedia(@CurrentUser() user: AuthUser, @Body() dto: SetRentalShopMediaDto) {
    return this.shops.setShopMedia(user, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Post('items')
  @HttpCode(HttpStatus.CREATED)
  createItem(@CurrentUser() user: AuthUser, @Body() dto: UpsertRentalItemDto) {
    return this.shops.upsertItem(user, null, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Patch('items/:itemId')
  updateItem(
    @Param('itemId', ParseUUIDPipe) itemId: string,
    @CurrentUser() user: AuthUser,
    @Body() dto: UpsertRentalItemDto,
  ) {
    return this.shops.upsertItem(user, itemId, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Delete('items/:itemId')
  @HttpCode(HttpStatus.OK)
  deactivateItem(@Param('itemId', ParseUUIDPipe) itemId: string, @CurrentUser() user: AuthUser) {
    return this.shops.deactivateItem(user, itemId);
  }

  @Authorize(MANAGE_RENTALS)
  @Post('closures')
  @HttpCode(HttpStatus.CREATED)
  addClosure(@CurrentUser() user: AuthUser, @Body() dto: CreateRentalClosureDto) {
    return this.shops.addClosure(user, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Delete('closures/:date')
  @HttpCode(HttpStatus.OK)
  removeClosure(@CurrentUser() user: AuthUser, @Param('date') date: string) {
    return this.shops.removeClosure(user, date);
  }

  @Authorize(MANAGE_RENTALS)
  @Post('reviews/:reviewId/reply')
  @HttpCode(HttpStatus.OK)
  reply(
    @Param('reviewId', ParseUUIDPipe) reviewId: string,
    @CurrentUser() user: AuthUser,
    @Body() dto: ReplyToRentalReviewDto,
  ) {
    return this.shops.replyToReview(user, reviewId, dto);
  }

  // ── One piece ───────────────────────────────────────────────────────────

  @OptionalAuth()
  @Get('items/:itemId')
  item(@Param('itemId', ParseUUIDPipe) itemId: string, @CurrentUser('id') viewerId?: string) {
    return this.shops.item(itemId, viewerId);
  }

  @OptionalAuth()
  @Get('items/:itemId/calendar')
  calendar(
    @Param('itemId', ParseUUIDPipe) itemId: string,
    @Query() query: RentalCalendarQueryDto,
    @CurrentUser('id') viewerId?: string,
  ) {
    return this.availability.calendar(itemId, query.from, query.days, viewerId);
  }

  @OptionalAuth()
  @Get('items/:itemId/quote')
  quote(@Param('itemId', ParseUUIDPipe) itemId: string, @Query() query: RentalQuoteQueryDto) {
    return this.bookings.quote(itemId, query);
  }

  @Authorize(OWN_RENTAL)
  @Post('items/:itemId/bookings')
  @HttpCode(HttpStatus.CREATED)
  book(
    @Param('itemId', ParseUUIDPipe) itemId: string,
    @CurrentUser() user: AuthUser,
    @Body() dto: CreateRentalBookingDto,
  ) {
    return this.bookings.book(user, itemId, dto);
  }

  // ── One shop ────────────────────────────────────────────────────────────

  @OptionalAuth()
  @Get(':id')
  detail(@Param('id') id: string, @CurrentUser('id') viewerId?: string) {
    return this.shops.detail(id, viewerId);
  }

  @OptionalAuth()
  @Get(':id/reviews')
  reviews(@Param('id', ParseUUIDPipe) id: string, @Query() page: PaginationDto) {
    return this.shops.reviews(id, page.page, page.limit);
  }
}

/**
 * «إيجاراتي» — and the shop's answers. Addressed by rental, not by shop: she
 * opens one from her list or a notification and never types a shop id.
 */
@SelfScoped(
  'every route resolves the rental first and checks the caller against its customer or its shop owner',
)
@Controller('rental-bookings')
export class RentalBookingsController {
  constructor(private readonly bookings: RentalBookingsService) {}

  @Authorize(OWN_RENTAL)
  @Get()
  mine(@CurrentUser('id') userId: string, @Query() query: RentalBookingQueryDto) {
    return this.bookings.mine(userId, query);
  }

  @Authorize(OWN_RENTAL)
  @Get(':id')
  detail(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser) {
    return this.bookings.detail(user, id);
  }

  @Authorize(OWN_RENTAL)
  @Post(':id/cancel')
  @HttpCode(HttpStatus.OK)
  cancel(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser, @Body() dto: CancelRentalDto) {
    return this.bookings.cancel(user, id, dto);
  }

  @Authorize(OWN_RENTAL)
  @Post(':id/reschedule')
  @HttpCode(HttpStatus.OK)
  reschedule(
    @Param('id', ParseUUIDPipe) id: string,
    @CurrentUser() user: AuthUser,
    @Body() dto: RescheduleRentalDto,
  ) {
    return this.bookings.reschedule(user, id, dto);
  }

  @Authorize(OWN_RENTAL)
  @Post(':id/review')
  @HttpCode(HttpStatus.CREATED)
  review(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser, @Body() dto: ReviewRentalDto) {
    return this.bookings.review(user, id, dto);
  }

  // ── The shop's verbs ────────────────────────────────────────────────────

  @Authorize(MANAGE_RENTALS)
  @Post(':id/confirm')
  @HttpCode(HttpStatus.OK)
  confirm(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser, @Body() dto: RentalShopNoteDto) {
    return this.bookings.confirm(user, id, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Post(':id/decline')
  @HttpCode(HttpStatus.OK)
  decline(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser, @Body() dto: DeclineRentalDto) {
    return this.bookings.decline(user, id, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Post(':id/picked-up')
  @HttpCode(HttpStatus.OK)
  pickedUp(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser, @Body() dto: RentalShopNoteDto) {
    return this.bookings.pickedUp(user, id, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Post(':id/returned')
  @HttpCode(HttpStatus.OK)
  returned(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser, @Body() dto: RentalShopNoteDto) {
    return this.bookings.returned(user, id, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Post(':id/complete')
  @HttpCode(HttpStatus.OK)
  complete(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser, @Body() dto: CompleteRentalDto) {
    return this.bookings.complete(user, id, dto);
  }

  @Authorize(MANAGE_RENTALS)
  @Post(':id/no-show')
  @HttpCode(HttpStatus.OK)
  noShow(@Param('id', ParseUUIDPipe) id: string, @CurrentUser() user: AuthUser, @Body() dto: RentalShopNoteDto) {
    return this.bookings.noShow(user, id, dto);
  }
}
