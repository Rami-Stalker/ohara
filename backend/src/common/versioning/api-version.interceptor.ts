import {
  CallHandler,
  ExecutionContext,
  Injectable,
  NestInterceptor,
} from '@nestjs/common';
import { Request } from 'express';
import { Observable } from 'rxjs';

import {
  canonicalPath,
  recordApiVersion,
  requestedApiVersion,
} from './api-versioning';

/**
 * Counts each API call against the version it asked for.
 *
 * An interceptor and not middleware on purpose: it runs only when a route
 * handler matched. Stored-media downloads (never versioned), probes for paths
 * that do not exist, and the health checks a load balancer sends every few
 * seconds would otherwise all count as "unversioned" for ever, and the number
 * that decides whether the bare paths can be retired could never reach zero.
 */
@Injectable()
export class ApiVersionInterceptor implements NestInterceptor {
  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    if (context.getType() === 'http') {
      const request = context.switchToHttp().getRequest<Request>();
      if (!canonicalPath(request.path).startsWith('/health')) {
        recordApiVersion(requestedApiVersion(request.path));
      }
    }
    return next.handle();
  }
}
