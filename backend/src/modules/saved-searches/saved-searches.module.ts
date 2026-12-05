import { Module } from '@nestjs/common';
import { NotificationsModule } from '../notifications/notifications.module';
import { SearchModule } from '../search/search.module';
import { SavedSearchesController } from './saved-searches.controller';
import { SavedSearchesScheduler } from './saved-searches.scheduler';
import { SavedSearchesService } from './saved-searches.service';

/** «بحث محفوظ». Asks `SearchService` the search screen's own question. */
@Module({
  imports: [SearchModule, NotificationsModule],
  controllers: [SavedSearchesController],
  providers: [SavedSearchesService, SavedSearchesScheduler],
})
export class SavedSearchesModule {}
