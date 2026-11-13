import { NotificationsModule } from '../notifications/notifications.module';
import { StockForecastService } from './stock-forecast.service';
import { SellerCommerceScheduler } from './seller-commerce.scheduler';
import { Module } from '@nestjs/common';
import { SellerDeliverySettingsController } from './seller-delivery-settings.controller';

import { PrismaModule } from '../../prisma/prisma.module';
import { CommissionsModule } from '../commissions/commissions.module';
import { DeliveryModule } from '../delivery/delivery.module';
import { FinanceModule } from '../finance/finance.module';
import { OrderWorkflowModule } from '../orders/workflow/order-workflow.module';
import { SellerCommerceController } from './seller-commerce.controller';
import { SellerCommerceService } from './seller-commerce.service';
import { SellerOrdersController } from './seller-orders.controller';
import { SellerOrdersService } from './seller-orders.service';
import { SellerCrmController } from './seller-crm.controller';
import { SellerCrmService } from './seller-crm.service';
import { SellerRetentionController } from './seller-retention.controller';
import { QuickRepliesController } from './quick-replies.controller';
import { QuickRepliesService } from './quick-replies.service';
import { PrepAlertsService } from './prep-alerts.service';

/**
 * The seller's own commerce surface: the figures she reads and the orders she
 * works. The two belong together — the dashboard's «طلبات بانتظار التأكيد»
 * counts the very queue the other half lets her clear.
 */
@Module({
  imports: [
    PrismaModule,
    CommissionsModule,
    DeliveryModule,
    OrderWorkflowModule,
    FinanceModule,
    NotificationsModule,
  ],
  controllers: [
    SellerCommerceController,
    SellerOrdersController,
    SellerCrmController,
    SellerRetentionController,
    SellerDeliverySettingsController,
    QuickRepliesController,
  ],
  providers: [
    SellerCommerceService,
    SellerOrdersService,
    SellerCrmService,
    StockForecastService,
    PrepAlertsService,
    QuickRepliesService,
    SellerCommerceScheduler,
  ],
  exports: [SellerOrdersService, SellerCrmService],
})
export class SellerCommerceModule {}
