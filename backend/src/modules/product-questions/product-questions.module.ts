import { Module } from '@nestjs/common';
import { NotificationsModule } from '../notifications/notifications.module';
import { ProductQuestionsController } from './product-questions.controller';
import { ProductQuestionsService } from './product-questions.service';

/** «أسئلة وأجوبة» on products. */
@Module({
  imports: [NotificationsModule],
  controllers: [ProductQuestionsController],
  providers: [ProductQuestionsService],
})
export class ProductQuestionsModule {}
